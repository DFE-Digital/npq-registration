module TeacherAuth
  class RefreshAccessToken
    include HTTParty

    # Teacher Auth says the refresh token has expired or was revoked. It will never work again.
    class TokenNoLongerValidError < StandardError; end

    # Teacher Auth also uses "invalid_grant" for other errors, so we check the description too.
    INVALID_GRANT_ERROR = "invalid_grant".freeze
    TOKEN_NO_LONGER_VALID_DESCRIPTION = "The specified refresh token is no longer valid.".freeze

    default_timeout 15.seconds
    raise_on 400..599

    def self.call(refresh_token:)
      new(refresh_token:).call
    end

    def initialize(refresh_token:)
      @refresh_token = refresh_token
    end

    def call
      response = self.class.post(
        "#{Rails.configuration.x.teacher_auth.domain.to_s.chomp('/')}/oauth2/token",
        body: {
          grant_type: "refresh_token",
          refresh_token: @refresh_token,
          client_id: Rails.configuration.x.teacher_auth.client_id,
          client_secret: Rails.configuration.x.teacher_auth.client_secret,
        },
        headers: { "Content-Type" => "application/x-www-form-urlencoded" },
      )

      response.parsed_response["refresh_token"]
    rescue HTTParty::ResponseError => e
      raise TokenNoLongerValidError, e.message if token_no_longer_valid?(e.response.body)

      raise
    end

  private

    def token_no_longer_valid?(body)
      error = JSON.parse(body.to_s)

      error["error"] == INVALID_GRANT_ERROR && error["error_description"] == TOKEN_NO_LONGER_VALID_DESCRIPTION
    rescue JSON::ParserError
      false
    end
  end
end
