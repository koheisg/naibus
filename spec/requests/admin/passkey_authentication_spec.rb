# frozen_string_literal: true

require 'rails_helper'
require 'webauthn/fake_authenticator'
require 'webauthn/fake_client'

RSpec.describe 'Admin passkey authentication', type: :request do
  let(:origin) { 'https://naibus.forward-cc.dev' }
  let(:authenticator) { WebAuthn::FakeAuthenticator.new }
  let(:client) { WebAuthn::FakeClient.new(origin, authenticator: authenticator) }

  around do |example|
    original_user = ENV.fetch('BASIC_AUTH_USER', nil)
    original_password = ENV.fetch('BASIC_AUTH_PASSWORD', nil)
    ENV['BASIC_AUTH_USER'] = 'admin'
    ENV['BASIC_AUTH_PASSWORD'] = 'bootstrap-secret'
    example.run
  ensure
    ENV['BASIC_AUTH_USER'] = original_user
    ENV['BASIC_AUTH_PASSWORD'] = original_password
  end

  def basic_auth_headers
    { 'HTTP_AUTHORIZATION' =>
      ActionController::HttpAuthentication::Basic.encode_credentials('admin', 'bootstrap-secret') }
  end

  def register_passkey(client:, headers: {}, nickname: 'Test passkey')
    post options_admin_passkeys_path, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    challenge = JSON.parse(response.body).fetch('challenge')
    credential = client.create(challenge: challenge)
    post admin_passkeys_path, params: { credential: credential, nickname: nickname },
                              headers: headers, as: :json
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

    it 'does not expose the Sidekiq console' do
      # The mount is behind a route constraint, so without an admin
      # session the route does not match at all.
      expect { get '/admin/sidekiq' }.to raise_error(ActionController::RoutingError)
    end
  end

  describe 'bootstrap (no passkey registered yet)' do
    it 'redirects the login page to the registration page' do
      get admin_login_path
      expect(response).to redirect_to(new_admin_passkey_path)
    end

    it 'requires Basic authentication for the registration page' do
      get new_admin_passkey_path
      expect(response).to have_http_status(:unauthorized)

      get new_admin_passkey_path, headers: basic_auth_headers
      expect(response).to have_http_status(:ok)
    end

    it 'registers the first passkey with Basic authentication and signs in' do
      expect do
        register_passkey(client: client, headers: basic_auth_headers)
      end.to change(AdminPasskey, :count).by(1)

      get admin_chat_threads_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'after the first passkey is registered' do
    before { create(:admin_passkey) }

    it 'rejects Basic authentication for the registration page' do
      get new_admin_passkey_path, headers: basic_auth_headers
      expect(response).to redirect_to(admin_login_path)
    end

    it 'rejects Basic authentication for admin pages' do
      get admin_chat_threads_path, headers: basic_auth_headers
      expect(response).to redirect_to(admin_login_path)
    end
  end

  describe 'passkey login' do
    before do
      register_passkey(client: client, headers: basic_auth_headers)
      delete admin_session_path
    end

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
    before { register_passkey(client: client, headers: basic_auth_headers) }

    it 'adds a second passkey while signed in' do
      second_client = WebAuthn::FakeClient.new(origin, authenticator: WebAuthn::FakeAuthenticator.new)

      expect do
        register_passkey(client: second_client, nickname: 'Second passkey')
      end.to change(AdminPasskey, :count).by(1)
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
