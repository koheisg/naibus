# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Workspace settings' do
  context 'without a workspace in the session' do
    it 'redirects every page to the top page' do
      get workspace_path
      expect(response).to redirect_to(root_path)

      get edit_workspace_path
      expect(response).to redirect_to(root_path)

      patch workspace_path, params: { workspace: { open_ai_model: 'gpt-6.1-terra' } }
      expect(response).to redirect_to(root_path)
    end
  end

  context 'after installing the app from Slack' do
    let(:client) { instance_double(Slack::Web::Client) }

    before do
      allow(Slack::Web::Client).to receive(:new).and_return(client)
      allow(client).to receive_messages(
        oauth_v2_access: { 'ok' => true, 'access_token' => 'access_token',
                           'team' => { 'id' => 'T0ACME' }, 'authed_user' => { 'id' => 'U0ADMIN' } },
        auth_test: { 'team' => 'Acme' }
      )
      get '/slack/auth/callback', params: { code: 'code' }
    end

    it 'shows and updates the settings' do
      get edit_workspace_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Acme')

      patch workspace_path, params: { workspace: { open_ai_model: 'gpt-6.1-terra' } }
      expect(response).to redirect_to(workspace_path)
      expect(Workspace.find_by(workspace_code: 'T0ACME').open_ai_model).to eq('gpt-6.1-terra')

      get workspace_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('team=T0ACME')
    end
  end
end
