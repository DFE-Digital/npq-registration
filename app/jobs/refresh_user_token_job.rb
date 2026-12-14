class RefreshUserTokenJob < ApplicationJob
  queue_as :default

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user&.needs_token_refresh?

    token_record = user.refresh_token
    new_token = TeacherAuth::RefreshAccessToken.call(refresh_token: token_record.token)
    token_record.store!(new_token)
  rescue StandardError => e
    Sentry.capture_exception(e, extra: { user_id: })
    remove_unused_overdue_token(user)
  end

private

  # An overdue token has failed to refresh for hours, so it has probably expired.
  # If no application is waiting for a TRN, nothing will use it: remove it, so we
  # stop trying to refresh it and stop the overdue token alert.
  def remove_unused_overdue_token(user)
    token_record = user&.refresh_token
    return unless token_record&.overdue_refresh?
    return if user.applications.where(lead_provider_approval_status: %i[pending accepted]).exists?

    token_record.destroy!
  end
end
