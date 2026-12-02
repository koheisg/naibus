# frozen_string_literal: true

FactoryBot.define do
  factory :admin_passkey do
    sequence(:credential_id) { |n| "credential-id-#{n}" }
    public_key { 'fake-public-key' }
    sign_count { 0 }
    nickname { 'Test passkey' }
  end
end
