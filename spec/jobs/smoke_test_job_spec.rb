# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SmokeTestJob, type: :job do
  let(:workspace) { create(:workspace, access_token: 'xoxb-1', open_ai_access_token: 'sk-1') }
  let(:slack_client) { instance_double(Slack::Web::Client, auth_test: { 'ok' => true }) }

  before do
    allow(HealthCheck).to receive(:commit).and_return('abcdef1')
    allow(Slack::Web::Client).to receive(:new).with(hash_including(token: 'xoxb-1')).and_return(slack_client)
    allow(OpenAiService).to receive(:call).and_return('OK')
  end

  describe '#perform' do
    def expect_log(level, message, **results)
      expect(Sentry.logger).to receive(level)
        .with(message, workspace_code: workspace.workspace_code, commit: 'abcdef1', **results)
    end

    it 'logs success' do
      expect_log(:info, 'Smoke test passed', openai: 'ok', slack: 'ok')
      described_class.perform_now(workspace, 'abcdef1')
    end

    it 'logs an OpenAI failure and still checks Slack' do
      allow(OpenAiService).to receive(:call).and_raise(Faraday::UnauthorizedError, 'sk-secret')
      expect_log(:error, 'Smoke test failed', openai: 'Faraday::UnauthorizedError', slack: 'ok')
      described_class.perform_now(workspace, 'abcdef1')
    end

    it 'logs an empty OpenAI answer as a failure' do
      allow(OpenAiService).to receive(:call).and_return(nil)
      expect_log(:error, 'Smoke test failed', openai: 'empty response', slack: 'ok')
      described_class.perform_now(workspace, 'abcdef1')
    end

    it 'logs a Slack failure' do
      allow(slack_client).to receive(:auth_test).and_raise(Slack::Web::Api::Errors::InvalidAuth, 'invalid_auth')
      expect_log(:error, 'Smoke test failed', openai: 'ok', slack: 'Slack::Web::Api::Errors::InvalidAuth')
      described_class.perform_now(workspace, 'abcdef1')
    end

    it 'also writes the result to the Rails log, which Render keeps' do
      allow(slack_client).to receive(:auth_test).and_raise(Slack::Web::Api::Errors::InvalidAuth, 'invalid_auth')
      allow(Rails.logger).to receive(:error)

      expect(described_class.new.perform(workspace, 'abcdef1')).to be(false)
      expect(Rails.logger).to have_received(:error).with(
        "Smoke test failed workspace_code=#{workspace.workspace_code} commit=abcdef1 " \
        'openai=ok slack=Slack::Web::Api::Errors::InvalidAuth'
      )
    end

    it 'returns true when both checks pass' do
      expect(described_class.new.perform(workspace, 'abcdef1')).to be(true)
    end

    context 'in the reply test workspace' do
      let(:workspace) do
        create(:workspace, workspace_code: 'T02QQ7JJ1', access_token: 'xoxb-1', open_ai_access_token: 'sk-1')
      end
      let(:replies) { [{ 'ts' => '1.1' }, { 'ts' => '1.2' }] }

      before do
        allow(slack_client).to receive(:chat_postMessage).and_return({ 'ts' => '1.1' })
        allow(slack_client).to receive(:conversations_replies).and_return({ 'messages' => replies })
        allow(SlackAppMentionJob).to receive(:perform_now)
      end

      it 'posts a question and checks that the production job answered it in the thread' do
        expect_log(:info, 'Smoke test passed', openai: 'ok', slack: 'ok', reply: 'ok')
        described_class.perform_now(workspace, 'abcdef1')

        expect(slack_client).to have_received(:chat_postMessage)
          .with(channel: 'C0BJQ3JHSDA', text: '疎通確認です（commit=abcdef1）。「OK」とだけ返してください。')
        thread = ChatThread.find_by!(message_code: 'smoke-test-1.1')
        expect(thread).to have_attributes(role: 'user', team_code: 'T02QQ7JJ1', channel_code: 'C0BJQ3JHSDA',
                                          ts_code: '1.1')
        expect(SlackAppMentionJob).to have_received(:perform_now).with(workspace, thread)
        expect(slack_client).to have_received(:conversations_replies).with(channel: 'C0BJQ3JHSDA', ts: '1.1')
      end

      context 'when no answer comes' do
        let(:replies) { [{ 'ts' => '1.1' }] }

        before { stub_const('SmokeTestJob::REPLY_WAIT', 0.seconds) }

        it 'logs a failure' do
          expect_log(:error, 'Smoke test failed', openai: 'ok', slack: 'ok', reply: 'no reply')
          described_class.perform_now(workspace, 'abcdef1')
        end
      end

      it 'logs a failure when the post fails' do
        allow(slack_client).to receive(:chat_postMessage).and_raise(Slack::Web::Api::Errors::NotInChannel, 'not_in_channel')
        expect_log(:error, 'Smoke test failed', openai: 'ok', slack: 'ok', reply: 'Slack::Web::Api::Errors::NotInChannel')
        described_class.perform_now(workspace, 'abcdef1')
      end
    end

    it 'posts nothing in other workspaces' do
      allow(slack_client).to receive(:chat_postMessage)
      described_class.perform_now(workspace, 'abcdef1')
      expect(slack_client).not_to have_received(:chat_postMessage)
    end

    it 'waits while the worker still runs another commit' do
      expect { described_class.perform_now(workspace, '1234567') }
        .to have_enqueued_job(described_class).with(workspace, '1234567')
      expect(OpenAiService).not_to have_received(:call)
    end
  end

  describe '.enqueue_on_boot' do
    before do
      workspace
      create(:workspace, open_ai_access_token: nil)
      allow(HealthCheck).to receive(:missing_env).and_return([])
    end

    it 'enqueues one job for each workspace with an OpenAI key' do
      expect { described_class.enqueue_on_boot }
        .to have_enqueued_job(described_class).with(workspace, 'abcdef1').once
    end

    def record_enqueued_test(commit, at:)
      SolidQueue::Job.create!(class_name: described_class.name, queue_name: 'default', created_at: at,
                              arguments: { 'arguments' => [{ '_aj_globalid' => 'gid://x' }, commit] }.to_json)
    end

    it 'does nothing when this commit was tested recently' do
      record_enqueued_test('abcdef1', at: 1.minute.ago)
      expect { described_class.enqueue_on_boot }.not_to have_enqueued_job(described_class)
    end

    it 'tests again after the window or for another commit' do
      record_enqueued_test('abcdef1', at: 11.minutes.ago)
      record_enqueued_test('1234567', at: 1.minute.ago)
      expect { described_class.enqueue_on_boot }.to have_enqueued_job(described_class).once
    end

    it 'does nothing when a required variable is missing' do
      allow(HealthCheck).to receive(:missing_env).and_return(['DATABASE_URL'])
      expect { described_class.enqueue_on_boot }.not_to have_enqueued_job(described_class)
    end

    it 'does not raise when the database is down' do
      allow(SolidQueue::Job).to receive(:where).and_raise(ActiveRecord::ConnectionNotEstablished)
      expect { described_class.enqueue_on_boot }.not_to raise_error
    end
  end
end
