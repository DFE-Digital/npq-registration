class RefreshUserTokenJob < ApplicationJob
  queue_as :default

  def perform(user_id)
    user = User.find_by(id: user_id)
    return unless user&.needs_token_refresh?

    token_record = user.refresh_token
    old_token = token_record.token
    new_token = TeacherAuth::RefreshAccessToken.call(refresh_token: old_token)
    token_record.store!(new_token)
  rescue TeacherAuth::RefreshAccessToken::TokenNoLongerValidError
    remove_token(token_record, old_token)
  rescue StandardError => e
    Sentry.capture_exception(e, extra: { user_id: })
  end

private

  # The user may have signed in while we were calling Teacher Auth. Then the record
  # has a new valid token and we must keep it.
  def remove_token(token_record, old_token)
    token_record.with_lock do
      token_record.destroy! if token_record.token == old_token
    end
  end
end
