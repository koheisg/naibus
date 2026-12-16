# frozen_string_literal: true

require 'rails_helper'
require 'support/admin_passkey_helper'

RSpec.describe 'Admin::ChatThreads', type: :request do
  include AdminPasskeyHelper

  before { sign_in_with_passkey }

  describe 'GET /admin' do
    it 'redirects to the chat threads' do
      get '/admin'

      expect(response).to redirect_to('/admin/chat_threads')
    end
  end

  describe 'GET /admin/chat_threads' do
    it 'shows the workspace name with its code' do
      create(:workspace, workspace_code: 'T0123', name: 'Example Team')
      create(:chat_thread, team_code: 'T0123')

      get admin_chat_threads_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Example Team', 'T0123')
    end

    it 'shows the code when the workspace is not registered' do
      create(:chat_thread, team_code: 'T9999')

      get admin_chat_threads_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('T9999')
    end

    it 'fetches a missing name only once per workspace' do
      slack_client = instance_double(Slack::Web::Client)
      workspace = create(:workspace, workspace_code: 'T0123', name: nil, access_token: 'xoxb-1')
      create_list(:chat_thread, 2, team_code: 'T0123')
      allow(Slack::Web::Client).to receive(:new).with(hash_including(token: 'xoxb-1')).and_return(slack_client)
      allow(slack_client).to receive(:auth_test).and_return({ 'team' => 'Fetched Team' })

      get admin_chat_threads_path

      expect(slack_client).to have_received(:auth_test).once
      expect(response.body.scan('Fetched Team').size).to eq(2)
      expect(workspace.reload.name).to eq('Fetched Team')
    end
  end

  describe 'GET /admin/chat_threads/:id' do
    it 'shows the workspace name' do
      create(:workspace, workspace_code: 'T0123', name: 'Example Team')

      get admin_chat_thread_path(create(:chat_thread, team_code: 'T0123'))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Example Team')
    end

    it 'opens a thread whose Slack ts contains a dot' do
      get admin_chat_thread_path(create(:chat_thread, message_code: 'ts-1702.0001'))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('ts-1702.0001')
    end
  end
end
