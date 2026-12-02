# frozen_string_literal: true

require 'webauthn/fake_authenticator'
require 'webauthn/fake_client'

module AdminPasskeyHelper
  # Creates a stored credential for the supplied fake client without
  # going through the registration endpoint, then signs in with it.
  def sign_in_with_passkey
    client = WebAuthn::FakeClient.new('https://naibus.forward-cc.dev',
                                      authenticator: WebAuthn::FakeAuthenticator.new)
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
      nickname: 'Test passkey'
    )

    post admin_session_options_path, as: :json
    expect(response).to have_http_status(:ok)
    challenge = JSON.parse(response.body).fetch('challenge')
    assertion = client.get(challenge: challenge)
    post admin_session_path, params: { credential: assertion }, as: :json
    expect(response).to have_http_status(:ok)
  end
end
