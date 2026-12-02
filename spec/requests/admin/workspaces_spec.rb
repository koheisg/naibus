# frozen_string_literal: true

require 'rails_helper'
require 'webauthn/fake_authenticator'
require 'webauthn/fake_client'

RSpec.describe 'Admin::Workspaces', type: :request do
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

  describe 'GET /admin/workspaces' do
    it 'requires passkey authentication' do
      get admin_workspaces_path

      expect(response).to redirect_to(admin_login_path)
    end

    it 'lists workspaces without exposing the OpenAI API key' do
      sign_in_with_passkey
      workspace = create(:workspace, open_ai_access_token: 'dummy-old-token')

      get admin_workspaces_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(workspace.workspace_code)
      expect(response.body).not_to include('dummy-old-token')
    end

    context 'when a workspace has no name yet' do
      let(:slack_client) { instance_double(Slack::Web::Client) }

      before do
        sign_in_with_passkey
        allow(Slack::Web::Client).to receive(:new).and_return(slack_client)
      end

      it 'lazily fetches the team name from Slack and saves it' do
        workspace = create(:workspace, name: nil)
        allow(slack_client).to receive(:team_info)
          .and_return({ 'team' => { 'name' => 'Fetched Team' } })

        get admin_workspaces_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Fetched Team')
        expect(workspace.reload.name).to eq('Fetched Team')
      end

      it 'renders the workspace code when the Slack API fails' do
        workspace = create(:workspace, name: nil)
        allow(slack_client).to receive(:team_info).and_raise(StandardError, 'slack api error')

        get admin_workspaces_path

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(workspace.workspace_code)
        expect(workspace.reload.name).to be_nil
      end
    end
  end

  describe 'PATCH /admin/workspaces/:id' do
    let!(:workspace) do
      create(:workspace, open_ai_access_token: 'dummy-old-token', open_ai_model: 'gpt-5-nano')
    end

    before { sign_in_with_passkey }

    it 'updates the OpenAI API key and model' do
      patch admin_workspace_path(workspace),
            params: { workspace: { open_ai_access_token: 'dummy-new-token', open_ai_model: 'gpt-5-mini' } }

      expect(response).to redirect_to(admin_workspaces_url)
      workspace.reload
      expect(workspace.open_ai_access_token).to eq('dummy-new-token')
      expect(workspace.open_ai_model).to eq('gpt-5-mini')
    end

    it 'keeps the current key when the token field is blank' do
      patch admin_workspace_path(workspace),
            params: { workspace: { open_ai_access_token: '', open_ai_model: 'gpt-5-mini' } }

      expect(response).to redirect_to(admin_workspaces_url)
      workspace.reload
      expect(workspace.open_ai_access_token).to eq('dummy-old-token')
      expect(workspace.open_ai_model).to eq('gpt-5-mini')
    end
  end
end
