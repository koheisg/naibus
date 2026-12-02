# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SlackAppMentionJob do
  describe '#perform' do
    subject { described_class.perform_now(workspace, chat_thread) }

    let(:workspace) { create(:workspace, open_ai_access_token: 'test-token') }
    let(:chat_thread) { create(:chat_thread, :user) }

    before { allow(OpenAiService).to receive(:call).and_return('foo bar') }

    specify do
      expect { subject }.to change(ChatThread.assistant, :count).by(1)
                        .and have_enqueued_job(SlackResponseJob)
    end

    specify 'is idempotent when the same mention is processed twice' do
      expect do
        described_class.perform_now(workspace, chat_thread)
        described_class.perform_now(workspace, chat_thread)
      end.to change(ChatThread.assistant, :count).by(1)
         .and have_enqueued_job(SlackResponseJob).exactly(1).times
    end

    context 'when OpenAI authentication fails' do
      before { allow(OpenAiService).to receive(:call).and_raise(Faraday::UnauthorizedError) }

      specify do
        expect(Sentry.logger).to receive(:error)
          .with('OpenAI authentication failed', workspace_code: workspace.workspace_code)
        expect { subject }.not_to raise_error
        expect(ChatThread.assistant.count).to eq(0)
        expect(SlackResponseJob).not_to have_been_enqueued
        expect(SlackNoticeJob).to have_been_enqueued
          .with(workspace, chat_thread, described_class::INVALID_KEY_NOTICE).once
      end
    end

    context 'when the workspace has no OpenAI access token' do
      let(:workspace) { create(:workspace, open_ai_access_token: nil) }

      specify do
        expect(OpenAiService).not_to receive(:call)
        expect(Sentry.logger).to receive(:error)
          .with('OpenAI access token is not set', workspace_code: workspace.workspace_code)
        expect { subject }.not_to change(ChatThread.assistant, :count)
        expect(SlackResponseJob).not_to have_been_enqueued
        expect(SlackNoticeJob).to have_been_enqueued
          .with(workspace, chat_thread, described_class::MISSING_KEY_NOTICE).once
      end
    end
  end
end
