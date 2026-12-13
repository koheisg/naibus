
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

    it 'sends the model and omits the web_search tool' do
      subject
      expect(responses).to have_received(:create) do |parameters:|
        expect(parameters).to include(model: 'gpt-6-luna')
        expect(parameters).not_to have_key(:tools)
      end
    end

    context 'with a model listed in WEB_SEARCH_MODELS' do
      before { stub_const('OpenAiService::WEB_SEARCH_MODELS', ['gpt-6.1-terra']) }

      let(:model) { 'gpt-6.1-terra' }

      it 'enables the web_search tool' do
        subject
        expect(responses).to have_received(:create)
          .with(hash_including(parameters: hash_including(tools: [{ type: 'web_search' }])))
      end
    end
  end
end
