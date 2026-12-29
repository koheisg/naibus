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

    context 'when the mention has no text and no image' do
      let(:chat_thread) { create(:chat_thread, :user, message: '') }

      specify do
        expect(OpenAiService).not_to receive(:call)
        expect { subject }.not_to change(ChatThread.assistant, :count)
        expect(SlackNoticeJob).to have_been_enqueued
          .with(workspace, chat_thread, described_class::EMPTY_NOTICE).once
      end
    end

    context 'when the mention has an image' do
      let(:chat_thread) do
        create(:chat_thread, :user, message: message, images: [{ 'id' => 'F1', 'url' => 'https://files.slack.com/F1.png' }])
      end
      let(:message) { 'これは何？' }
      let(:data_url) { 'data:image/png;base64,UE5H' }

      before { allow(SlackImage).to receive(:data_url).and_return(data_url) }

      it 'sends the text and the image to OpenAI' do
        subject
        expect(SlackImage).to have_received(:data_url).with('https://files.slack.com/F1.png', workspace.access_token)
        expect(OpenAiService).to have_received(:call) do |messages:, **|
          expect(messages.last).to eq(role: 'user',
                                      content: [{ type: 'input_text', text: 'これは何？' },
                                                { type: 'input_image', image_url: data_url }])
        end
      end

      context 'without text' do
        let(:message) { '' }

        it 'sends only the image' do
          subject
          expect(OpenAiService).to have_received(:call) do |messages:, **|
            expect(messages.last).to eq(role: 'user', content: [{ type: 'input_image', image_url: data_url }])
          end
        end
      end

      context 'when the image cannot be read' do
        let(:data_url) { nil }

        it 'tells OpenAI the image could not be read' do
          expect(Sentry.logger).to receive(:warn)
            .with('Slack image could not be read', workspace_code: workspace.workspace_code)
          subject
          expect(OpenAiService).to have_received(:call) do |messages:, **|
            expect(messages.last[:content]).to eq([{ type: 'input_text', text: 'これは何？' },
                                                   { type: 'input_text', text: described_class::UNREADABLE_IMAGE_NOTE }])
          end
        end
      end
    end

    context 'when an earlier message in the thread has an image' do
      let(:images) { [{ 'id' => 'F1', 'url' => 'https://files.slack.com/F1.png' }] }
      let!(:earlier) do
        create(:chat_thread, :user, ts_code: 'ts-1', message: 'これは何？', images:, created_at: 2.minutes.ago)
      end
      let(:chat_thread) { create(:chat_thread, :user, ts_code: 'ts-1', message: '色は？') }

      before do
        create(:chat_thread, :assistant, message_code: earlier.message_code, ts_code: 'ts-1', message: '猫です',
                                         created_at: 1.minute.ago)
        allow(SlackImage).to receive(:data_url).and_return('data:image/png;base64,UE5H')
        allow(OpenAiService).to receive(:describe_images).and_return('白い猫が座っている')
      end

      it 'sends the image once as a description and saves it' do
        subject
        expect(OpenAiService).to have_received(:describe_images)
          .with(data_urls: ['data:image/png;base64,UE5H'], access_token: 'test-token', model: workspace.open_ai_model)
        expect(ChatThread.find("user:#{earlier.message_code}").image_description).to eq('白い猫が座っている')
        expect(OpenAiService).to have_received(:call) do |messages:, **|
          expect(messages[1..]).to eq(
            [{ role: 'user', content: "これは何？\n\n#{described_class::IMAGE_DESCRIPTION_HEADING}\n白い猫が座っている" },
             { role: 'assistant', content: '猫です' },
             { role: 'user', content: '色は？' }]
          )
        end
      end

      context 'when the description is already saved' do
        before { earlier.update_attributes!(image_description: '白い猫') }

        it 'neither downloads nor describes the image again' do
          subject
          expect(SlackImage).not_to have_received(:data_url)
          expect(OpenAiService).not_to have_received(:describe_images)
        end
      end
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
