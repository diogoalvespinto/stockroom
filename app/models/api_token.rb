class ApiToken < ApplicationRecord
  belongs_to :user

  LAST_USED_PRECISION = 1.minute

  attr_reader :token

  validates :name, presence: true, length: { maximum: 100 }

  scope :active, -> { where(revoked_at: nil) }

  before_create :generate_token

  def self.digest(token)
    OpenSSL::Digest::SHA256.hexdigest(token)
  end

  def self.authenticate(token)
    return if token.blank?

    active.find_by(token_digest: digest(token))&.tap(&:record_use)
  end

  def record_use
    touch(:last_used_at) unless last_used_at&.after?(LAST_USED_PRECISION.ago)
  end

  def revoke
    update!(revoked_at: Time.current) unless revoked?
  end

  def revoked?
    revoked_at.present?
  end

  private
    def generate_token
      @token = SecureRandom.base58(32)
      self.token_digest = self.class.digest(@token)
    end
end
