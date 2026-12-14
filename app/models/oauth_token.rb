class OauthToken < ApplicationRecord
  REFRESH_LIFETIME = 72.hours.freeze
  REFRESH_OVERDUE_GRACE = 8.hours.freeze

  belongs_to :user

  enum :token_type, {
    refresh_token: "refresh_token",
    access_token: "access_token",
  }

  scope :needs_refresh,
        -> { refresh_token.where(token_updated_at: ...REFRESH_LIFETIME.ago) }

  scope :overdue_refresh,
        -> { refresh_token.where(token_updated_at: ...overdue_refresh_cutoff) }

  encrypts :token

  validates :token, presence: true
  validates :token_updated_at, presence: true
  validates :user_id, uniqueness: { scope: :token_type }

  def self.overdue_refresh_cutoff
    (REFRESH_LIFETIME + REFRESH_OVERDUE_GRACE).ago
  end

  def store!(token)
    update!(token:,
            token_updated_at: Time.current)
  end

  def overdue_refresh?
    token_updated_at < self.class.overdue_refresh_cutoff
  end
end
