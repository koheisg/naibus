# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin::Workspaces', type: :request do
  let(:auth_headers) do
    { 'Authorization' => ActionController::HttpAuthentication::Basic.encode_credentials('admin', 'password') }
  end

  around do |example|
    original_user = ENV.fetch('BASIC_AUTH_USER', nil)
    original_password = ENV.fetch('BASIC_AUTH_PASSWORD', nil)
    ENV['BASIC_AUTH_USER'] = 'admin'
    ENV['BASIC_AUTH_PASSWORD'] = 'password'
    example.run
    ENV['BASIC_AUTH_USER'] = original_user
    ENV['BASIC_AUTH_PASSWORD'] = original_password
  end

  describe 'GET /admin/workspaces' do
    it 'requires basic authentication' do
      get admin_workspaces_path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists workspaces without exposing the OpenAI API key' do
      workspace = create(:workspace, open_ai_access_token: 'sk-secret-token-1234')

      get admin_workspaces_path, headers: auth_headers

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(workspace.workspace_code)
      expect(response.body).not_to include('sk-secret-token-1234')
    end
  end

  describe 'PATCH /admin/workspaces/:id' do
    let!(:workspace) do
      create(:workspace, open_ai_access_token: 'sk-old-token-9999', open_ai_model: 'gpt-5-nano')
    end

    it 'updates the OpenAI API key and model' do
      patch admin_workspace_path(workspace),
            params: { workspace: { open_ai_access_token: 'sk-new-token-5555', open_ai_model: 'gpt-5-mini' } },
            headers: auth_headers

      expect(response).to redirect_to(admin_workspaces_url)
      workspace.reload
      expect(workspace.open_ai_access_token).to eq('sk-new-token-5555')
      expect(workspace.open_ai_model).to eq('gpt-5-mini')
    end

    it 'keeps the current key when the token field is blank' do
      patch admin_workspace_path(workspace),
            params: { workspace: { open_ai_access_token: '', open_ai_model: 'gpt-5-mini' } },
            headers: auth_headers

      expect(response).to redirect_to(admin_workspaces_url)
      workspace.reload
      expect(workspace.open_ai_access_token).to eq('sk-old-token-9999')
      expect(workspace.open_ai_model).to eq('gpt-5-mini')
    end
  end
end
