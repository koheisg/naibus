# frozen_string_literal: true

require 'rails_helper'
require 'webauthn/fake_authenticator'
require 'webauthn/fake_client'

RSpec.describe 'Admin passkey authentication', type: :request do
  let(:origin) { 'https://naibus.forward-cc.dev' }
  let(:authenticator) { WebAuthn::FakeAuthenticator.new }
  let(:client) { WebAuthn::FakeClient.new(origin, authenticator: authenticator) }

  def legacy_auth_headers
    { 'HTTP_AUTHORIZATION' =>
      ActionController::HttpAuthentication::Basic.encode_credentials('admin', 'legacy-secret') }
  end

  # Creates a stored credential for the supplied fake client without
  # going through the registration endpoint, so examples can start from
  # the final state where passkey management requires a signed-in
  # session even when no passkey existed beforehand.
  def seed_passkey(client:, nickname: 'Test passkey')
    options = AdminPasskey.relying_party.options_for_registration(
      user: AdminPasskey.user_entity,
      exclude: AdminPasskey.pluck(:credential_id),
      authenticator_selection: { resident_key: 'preferred', user_verification: 'preferred' }
    )
    credential = client.create(challenge: options.challenge)
    webauthn_credential = AdminPasskey.relying_party.verify_registration(credential, options.challenge)
    raise 'Failed to verify the fake passkey registration' unless webauthn_credential

    AdminPasskey.create!(
      credential_id: webauthn_credential.id,
      public_key: webauthn_credential.public_key,
      sign_count: webauthn_credential.sign_count,
      nickname: nickname
    )
  end

  def register_passkey(client:, nickname: 'Test passkey')
    post options_admin_passkeys_path, as: :json
    expect(response).to have_http_status(:ok)
    challenge = JSON.parse(response.body).fetch('challenge')
    credential = client.create(challenge: challenge)
    post admin_passkeys_path, params: { credential: credential, nickname: nickname }, as: :json
    expect(response).to have_http_status(:ok)
    AdminPasskey.find_by!(credential_id: credential.fetch('id'))
  end

  def log_in_with_passkey(client:)
    post admin_session_options_path, as: :json
    expect(response).to have_http_status(:ok)
    challenge = JSON.parse(response.body).fetch('challenge')
    assertion = client.get(challenge: challenge)
    post admin_session_path, params: { credential: assertion }, as: :json
    expect(response).to have_http_status(:ok)
  end

  describe 'unauthenticated access' do
    it 'redirects admin pages to the login page' do
      get admin_chat_threads_path
      expect(response).to redirect_to(admin_login_path)
    end

    it 'does not expose the job console' do
      # The mount is behind a route constraint, so without an admin
      # session the route does not match at all.
      expect { get '/admin/jobs' }.to raise_error(ActionController::RoutingError)
    end
  end

  describe 'when no passkey is registered' do
    it 'shows the login page instead of a registration redirect' do
      get admin_login_path
      expect(response).to have_http_status(:ok)
    end

    it 'does not allow an unauthenticated visitor to register a passkey' do
      get new_admin_passkey_path
      expect(response).to redirect_to(admin_login_path)

      post options_admin_passkeys_path, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(AdminPasskey.count).to eq(0)
    end

    it 'does not grant access with legacy authorization headers' do
      get new_admin_passkey_path, headers: legacy_auth_headers
      expect(response).to redirect_to(admin_login_path)

      get admin_chat_threads_path, headers: legacy_auth_headers
      expect(response).to redirect_to(admin_login_path)
    end
  end

  describe 'after a passkey is registered' do
    before { create(:admin_passkey) }

    it 'does not grant registration access with legacy authorization headers' do
      get new_admin_passkey_path, headers: legacy_auth_headers
      expect(response).to redirect_to(admin_login_path)
    end

    it 'does not grant admin access with legacy authorization headers' do
      get admin_chat_threads_path, headers: legacy_auth_headers
      expect(response).to redirect_to(admin_login_path)
    end
  end

  describe 'passkey login' do
    before { seed_passkey(client: client) }

    it 'logs in with the registered passkey and updates sign_count and last_used_at' do
      passkey = AdminPasskey.last
      previous_sign_count = passkey.sign_count

      log_in_with_passkey(client: client)

      get admin_chat_threads_path
      expect(response).to have_http_status(:ok)

      passkey.reload
      expect(passkey.sign_count).to be > previous_sign_count
      expect(passkey.last_used_at).to be_present
    end

    it 'rejects an assertion without a prior challenge' do
      assertion = client.get(challenge: Base64.urlsafe_encode64(SecureRandom.random_bytes(32), padding: false))
      post admin_session_path, params: { credential: assertion }, as: :json
      expect(response).to have_http_status(422)

      get admin_chat_threads_path
      expect(response).to redirect_to(admin_login_path)
    end
  end

  describe 'passkey management' do
    before do
      seed_passkey(client: client)
      log_in_with_passkey(client: client)
    end

    it 'adds a second passkey while signed in' do
      second_client = WebAuthn::FakeClient.new(origin, authenticator: WebAuthn::FakeAuthenticator.new)

      expect do
        register_passkey(client: second_client, nickname: 'Second passkey')
      end.to change(AdminPasskey, :count).by(1)
    end

    it 'shows the job console' do
      get '/admin/jobs'
      follow_redirect! while response.redirect?

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Queues')
    end

    it 'does not allow deleting the last passkey' do
      passkey = AdminPasskey.last

      expect do
        delete admin_passkey_path(passkey)
      end.not_to change(AdminPasskey, :count)
      expect(response).to redirect_to(admin_passkeys_path)
    end
  end
end
