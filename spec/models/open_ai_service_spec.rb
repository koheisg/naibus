
# frozen_string_literal: true

require 'rails_helper'

RSpec.describe OpenAiService, type: :model do
  describe '.call' do
    subject { described_class.call(messages: messages, access_token: access_token, model: model) }

    let(:messages) { [{ role: 'user', content: 'Hello!' }] }
    let(:access_token) { 'test_access_token' }
    let(:model) { 'gpt-6-luna' }
    let(:mock_response) do
      {
        'output' => [
          { 'type' => 'web_search_call', 'status' => 'completed' },
          { 'type' => 'message', 'role' => 'assistant',
            'content' => [{ 'type' => 'output_text', 'text' => 'Hi there!' }] }
        ]
      }
    end
    let(:responses) { instance_double(OpenAI::Responses, create: mock_response) }
    let(:openai_client) { instance_double(OpenAI::Client, responses: responses) }

    before { allow(OpenAI::Client).to receive(:new).and_return(openai_client) }

    it { is_expected.to eq('Hi there!') }

    Workspace::OPEN_AI_MODELS.each do |workspace_model|
      context "with #{workspace_model}" do
        let(:model) { workspace_model }

        it 'enables the web_search tool' do
          subject
          expect(responses).to have_received(:create)
            .with(hash_including(parameters: hash_including(model: workspace_model, tools: [{ type: 'web_search' }])))
        end
      end
    end

    context 'with a model not listed in WEB_SEARCH_MODELS' do
      let(:model) { 'some-other-model' }

      it 'omits the web_search tool' do
        subject
        expect(responses).to have_received(:create) do |parameters:|
          expect(parameters).not_to have_key(:tools)
        end
      end
    end
  end

  describe '.describe_images' do
    subject { described_class.describe_images(data_urls: ['data:image/png;base64,UE5H'], access_token: 'token') }

    let(:responses) do
      instance_double(OpenAI::Responses,
                      create: { 'output' => [{ 'type' => 'message',
                                               'content' => [{ 'type' => 'output_text', 'text' => '白い猫' }] }] })
    end

    before { allow(OpenAI::Client).to receive(:new).and_return(instance_double(OpenAI::Client, responses:)) }

    it 'sends the images without web search and returns the description' do
      expect(subject).to eq('白い猫')
      expect(responses).to have_received(:create) do |parameters:|
        expect(parameters[:input]).to eq(
          [{ role: 'user', content: [{ type: 'input_image', image_url: 'data:image/png;base64,UE5H' }] }]
        )
        expect(parameters[:instructions]).to eq(described_class::DESCRIBE_IMAGES_INSTRUCTIONS)
        expect(parameters).not_to have_key(:tools)
      end
    end
  end
end
