# frozen_string_literal: true

# A passkey (WebAuthn credential) for the single operator of the admin
# console. Passkeys are intentionally not tied to User records: Users are
# Slack workspace members, while this credential belongs to the operator.
class AdminPasskey
  include Dynamoid::Document
  include DynamoidIdentity

  # How long an admin session stays valid after a passkey authentication.
  SESSION_LIFETIME = 12.hours

  table name: :admin_passkeys, key: :credential_id
  field :public_key
  field :sign_count, :integer, default: 0
  field :nickname
  field :last_used_at, :datetime

  validates :credential_id, presence: true
  validates :public_key, presence: true
  validates :sign_count, presence: true

  def self.oldest_first
    all.to_a.sort_by(&:created_at)
  end

  def self.credential_ids
    all.map(&:credential_id)
  end

  def self.relying_party
    WebAuthn::RelyingParty.new(
      allowed_origins: ENV.fetch('WEBAUTHN_ALLOWED_ORIGINS', 'https://naibus.forward-cc.dev').split(','),
      id: ENV.fetch('WEBAUTHN_RP_ID', 'naibus.forward-cc.dev'),
      name: ENV.fetch('WEBAUTHN_RP_NAME', 'Naibus Admin')
    )
  end

  # The admin console has exactly one operator, so the WebAuthn user
  # handle is a fixed value rather than a per-user id.
  def self.user_entity
    { id: 'naibus-admin', name: 'Naibus Admin', display_name: 'Naibus Admin' }
  end
end
