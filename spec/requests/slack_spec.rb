# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Slack' do
  describe 'POST /slack/endpoint' do
    subject(:post_request) { post '/slack/endpoint', params: body, headers: headers }

    let(:signing_secret) { 'signing_secret' }
    let(:signing_key) { signing_secret }
    let(:timestamp) { Time.now.to_i }
    let(:body) { params.to_json }
    let(:signature) { "v0=#{OpenSSL::HMAC.hexdigest('SHA256', signing_key, "v0:#{timestamp}:#{body}")}" }
    let(:headers) do
      { 'Content-Type' => 'application/json',
        'X-Slack-Request-Timestamp' => timestamp.to_s,
        'X-Slack-Signature' => signature }
    end

    before { allow(Slack::Events.config).to receive(:signing_secret).and_return(signing_secret) }

    describe 'signature verification' do
      let(:params) { { event: { type: 'app_mention', text: '@naibus foo bar' }, team_id: 'xxxxx' } }

      before { create(:workspace, workspace_code: 'xxxxx') }

      shared_examples 'a rejected request' do
        it 'returns 401 without processing the event' do
          expect(Sentry.logger).to receive(:warn).with('Rejected Slack request', reason: /Slack::Events::Request/)
          expect { post_request }.not_to change(ChatThread, :count)
          expect(response).to have_http_status(401)
          expect(SlackAppMentionJob).not_to have_been_enqueued
        end
      end

      context 'when signed with a different secret' do
        let(:signing_key) { 'other_secret' }

        it_behaves_like 'a rejected request'
      end

      context 'when the body was changed after signing' do
        let(:signature) { "v0=#{OpenSSL::HMAC.hexdigest('SHA256', signing_key, "v0:#{timestamp}:{}")}" }

        it_behaves_like 'a rejected request'
      end

      context 'when the timestamp is too old' do
        let(:timestamp) { 10.minutes.ago.to_i }

        it_behaves_like 'a rejected request'
      end

      context 'when the signature headers are missing' do
        let(:headers) { { 'Content-Type' => 'application/json' } }

        it_behaves_like 'a rejected request'
      end

      [nil, ''].each do |secret|
        context "when the signing secret is #{secret.inspect}" do
          let(:signing_secret) { secret }
          let(:signing_key) { '' }

          it 'raises instead of accepting the request' do
            expect { post_request }.to raise_error(Slack::Events::Request::MissingSigningSecret)
          end
        end
      end
    end

    context 'when params["type"] == "url_verification"' do
      let(:params) { { type: 'url_verification', token: 'token', challenge: 'challenge' } }

      it 'returns 200' do
        post_request
        expect(response).to have_http_status(200)
        expect(response.body).to eq({ challenge: 'challenge' }.to_json)
      end
    end

    context 'when params has no "event" (e.g. app_uninstalled)' do
      let(:params) { { type: 'app_uninstalled', team_id: 'xxxxx' } }

      it 'returns 200' do
        post_request
        expect(response).to have_http_status(200)
        expect(response.body).to eq('')
      end
    end

    context 'when params["event"]["type"] == "app_mention"' do
      let(:params) { { event: { type: 'app_mention', text: '@naibus foo bar' }, team_id: 'xxxxx' } }

      it 'returns 404' do
        expect { post_request }.to raise_error(Dynamoid::Errors::RecordNotFound)
      end
    end

    context 'when params["event"]["type"] = "app_mention"' do
      let(:params) {  { event: { type: 'app_mention', text: '@naibus foo bar' }, team_id: 'xxxxx' } }

      before do
        create(:workspace, workspace_code: 'xxxxx')
      end

      it 'returns 200' do
        expect { post_request }.to change(ChatThread, :count).by(1)
                                         .and have_enqueued_job(SlackAppMentionJob)
        expect(response).to have_http_status(200)
        expect(response.body).to eq('')
      end

      context 'with an attached image' do
        let(:params) do
          { event: { type: 'app_mention', text: '<@U1> これは何？',
                     files: [{ id: 'F1', mimetype: 'image/png', url_private: 'https://files.slack.com/F1.png' }] },
            team_id: 'xxxxx' }
        end

        it 'saves the text without the mention and the image' do
          post_request
          thread = ChatThread.all.to_a.last
          expect(thread.message).to eq('これは何？')
          expect(thread.images.map { _1.to_h.stringify_keys })
            .to eq([{ 'id' => 'F1', 'url' => 'https://files.slack.com/F1.png' }])
        end
      end

      context 'when Slack sends the same event again' do
        let(:params) do
          { event: { type: 'app_mention', text: '@naibus foo bar', client_msg_id: 'msg-1', ts: '1.1' },
            team_id: 'xxxxx' }
        end

        it 'answers it once' do
          expect { 2.times { post_request } }.to have_enqueued_job(SlackAppMentionJob).once
          expect(response).to have_http_status(200)
        end
      end

      context 'when the message has no client_msg_id' do
        let(:params) { { event: { type: 'app_mention', text: '@naibus foo bar', ts: '1.1' }, team_id: 'xxxxx' } }

        it 'keys the message by its ts' do
          post_request
          expect(ChatThread.find('user:ts-1.1')).to have_attributes(ts_code: '1.1')
        end
      end
    end

    context 'when params["event"]["type"] = "reaction_added" && params["event"]["reaction"] == "naibus"' do
      let(:params) do
        { event: { type: 'reaction_added',
                   reaction: 'naibus',
                   item: { channel: 'channel_code', ts: 'ts_code' } },
          authorizations: [{ team_id: 'xxxxx' }] }
      end
      before do
        create(:workspace, workspace_code: 'xxxxx')
      end

      it 'returns 200' do
        expect { post_request }.to have_enqueued_job(SlackRetriveConversationJob)
        expect(response).to have_http_status(200)
        expect(response.body).to eq('')
      end

      context 'when params has no "authorizations"' do
        let(:params) do
          { event: { type: 'reaction_added',
                     reaction: 'naibus',
                     item: { channel: 'channel_code', ts: 'ts_code' } },
            team_id: 'xxxxx' }
        end

        it 'falls back to the top-level team_id' do
          expect { post_request }.to have_enqueued_job(SlackRetriveConversationJob)
            .with(Workspace.find('xxxxx'), 'channel_code', 'ts_code')
          expect(response).to have_http_status(200)
        end
      end
    end
  end

  describe 'GET /slack/auth/callback' do
    context 'when params[:error]' do
      it 'redirects to root_path' do
        get '/slack/auth/callback', params: { error: 'error' }
        expect(response).to redirect_to(root_path)
      end
    end

    context 'when !params[:error]' do
      let(:client) { instance_double(Slack::Web::Client) }
      let(:res) do
        {
          'ok' => true,
          'access_token' => 'access_token',
          'team' => { 'id' => 'workspace_id' },
          'authed_user' => { 'id' => 'user_id' }
        }
      end
      before do
        allow(Slack::Web::Client).to receive(:new).and_return(client)
        allow(client).to receive(:oauth_v2_access).and_return(res)
        allow(client).to receive(:auth_test)
          .and_return({ 'team' => 'Example Team' })
      end
      it 'redirects to edit_workspace_path' do
        get '/slack/auth/callback', params: { code: 'code' }
        expect(response).to redirect_to(edit_workspace_path)
      end

      it 'saves the team name returned by auth.test on the workspace' do
        get '/slack/auth/callback', params: { code: 'code' }
        expect(response).to redirect_to(edit_workspace_path)
        expect(Workspace.find('workspace_id').name).to eq('Example Team')
      end

      context 'when auth.test fails' do
        before do
          allow(client).to receive(:auth_test).and_raise(StandardError, 'slack api error')
        end

        it 'still completes the auth flow without a name' do
          get '/slack/auth/callback', params: { code: 'code' }
          expect(response).to redirect_to(edit_workspace_path)
          expect(Workspace.find('workspace_id').name).to be_nil
        end
      end
    end
  end
end
