# frozen_string_literal: true

require "omniauth/strategies/teacher_auth"

Devise.setup do |config|
  require "devise/orm/active_record"

  if Rails.env.test?
    config.secret_key = "devisebequiet1111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111"
  end

  teacher_auth_domain = Rails.configuration.x.teacher_auth.domain

  config.omniauth :teacher_auth,
                  allow_authorize_params: %i[start_now],
                  callback_path: "/users/auth/teacher_auth/callback",
                  client_options: {
                    host: teacher_auth_domain ? URI(teacher_auth_domain).host : nil,
                    identifier: Rails.configuration.x.teacher_auth.client_id,
                    redirect_uri: "#{ENV['HOSTING_DOMAIN']}/users/auth/teacher_auth/callback",
                    secret: Rails.configuration.x.teacher_auth.client_secret,
                  },
                  issuer: teacher_auth_domain,
                  post_logout_redirect_uri: "#{ENV['HOSTING_DOMAIN']}/sign-out",
                  strategy_class: Omniauth::Strategies::TeacherAuth
end
