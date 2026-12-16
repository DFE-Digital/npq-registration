class OmniauthController < Devise::OmniauthCallbacksController
  OMNIAUTH_ERROR_STRATEGY_KEY = "omniauth.error.strategy".freeze
  OMNIAUTH_ERROR_TYPE = "omniauth.error.type".freeze

  SESSION_RESET_RETAINED_KEYS = [
    "log_session_id",
    RegistrationWizard::STORE_SESSION_KEY,
    "feature_flag_id",
  ].freeze

  skip_before_action :verify_authenticity_token, only: [Omniauth::Strategies::TeacherAuth::NAME]
  skip_before_action :authenticate_user!

  def teacher_auth
    reset_session_and_copy_allowed_session_data

    # Store id_token for OIDC logout (required as id_token_hint parameter)
    session[:id_token] = provider_data.credentials.id_token

    @user = User.find_or_create_from_teacher_auth(
      provider_data:,
      feature_flag_id: session["feature_flag_id"],
    )
    if @user
      session["user_id"] = @user.id
      @user.set_closed_registration_feature_flag
      sign_in_and_redirect @user
    else
      redirect_to failed_sign_in_path
    end
  end

  def failure
    if logged_in_user.present?
      if signed_in_with_attempted_provider?
        return redirect_to after_sign_in_path_for(current_user)
      elsif current_user.get_an_identity_provider? && attempted_strategy_name == Omniauth::Strategies::TeacherAuth::NAME.to_s
        redirect_path = post_gai_failure_path
        reset_session
        return redirect_to redirect_path
      end
    end

    Rails.logger.info("[GAI][omniauth_failure] uid=#{try_to_extract_user_uid} error=#{try_to_extract_error_type}")

    unless csrf_detected?
      send_error_to_sentry(
        "Omniauth login failure",
        contexts: {
          "Strategy" => { name: strategy_name },
          "Error" => { "error.type" => request.env[OMNIAUTH_ERROR_TYPE].to_s },
        },
      )
    end

    flash[:error] = failure_message
    redirect_to failed_sign_in_path
  end

private

  def provider_data
    @provider_data ||= request.env["omniauth.auth"]
  end

  def multibyte_email_characters(email)
    email.each_char.filter_map.with_index do |c, i|
      next unless c.bytesize > 1

      "Character #{i} = U+" + c.ord.to_s(16).upcase
    end
  end

  def send_error_to_sentry(message, contexts: {})
    Sentry.with_scope do |scope|
      contexts.each do |context_name, context|
        scope.set_context(context_name, context)
      end

      exception = RuntimeError.new(message)
      Sentry.capture_exception(exception)
    end
  end

  def failure_message
    "There was an error. Please try again in a few moments. If this problem persists, contact us at continuing-professional-development@digital.education.gov.uk"
  end

  def failed_sign_in_path
    registration_wizard_show_path(:start)
  end

  def after_sign_in_path_for(user)
    if request.env["omniauth.params"] &&
        request.env["omniauth.params"]["request_email_updates"] == "true"
      return new_email_update_path
    end

    return account_path unless user_continuing_registration?

    continue_questionnaire_path(user)
  end

  def user_continuing_registration?
    request.env["omniauth.params"]&.fetch("start_now", nil) == "true"
  end

  def attempted_strategy_name
    request.env[OMNIAUTH_ERROR_STRATEGY_KEY]&.name&.to_s
  end

  def signed_in_with_attempted_provider?
    attempted_strategy_name.present? && current_user.provider == attempted_strategy_name
  end

  def post_gai_failure_path
    if Flipper.enabled?(Feature::CLOSED_REGISTRATION_ENABLED) &&
        !Flipper.enabled?(Feature::REGISTRATION_OPEN)
      closed_registration_exception_path
    else
      root_path
    end
  end

  def continue_questionnaire_step
    if Flipper.enabled?(Feature::CLOSED_REGISTRATION_ENABLED) &&
        !Flipper.enabled?(Feature::REGISTRATION_OPEN)
      :start
    else
      :login_callback
    end
  end

  def continue_questionnaire_path(user)
    wizard = RegistrationWizard.new(
      current_step: continue_questionnaire_step,
      store: session[RegistrationWizard::STORE_SESSION_KEY],
      params: {},
      request:,
      current_user: user,
    )

    registration_wizard_show_path(wizard.next_step_path)
  end

  def try_to_extract_user_uid
    provider_data.uid
  rescue StandardError
    "unknown-provider-uid"
  end

  def try_to_extract_error_type
    request.env["omniauth.error.type"]
  rescue StandardError
    "unknown-error-type"
  end

  def strategy_name
    # Anything with the word auth in gets filtered in Sentry
    if request.env[OMNIAUTH_ERROR_STRATEGY_KEY]&.name&.to_s == "teacher_auth"
      return "onelogin"
    end

    request.env[OMNIAUTH_ERROR_STRATEGY_KEY].name
  end

  def reset_session_and_copy_allowed_session_data
    retained_values = session.to_h.slice(*SESSION_RESET_RETAINED_KEYS)

    reset_session.tap do
      retained_values.each { |k, v| session[k] = v }
    end
  end

  def csrf_detected?
    request.env[OMNIAUTH_ERROR_TYPE] == :csrf_detected
  end
end
