# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SlackImage do
  describe '.from_slack_files' do
    it 'keeps images with their smallest rendition and drops other files' do
      files = [
        { 'id' => 'F1', 'mimetype' => 'image/png', 'url_private' => 'https://files.slack.com/F1.png',
          'thumb_1024' => 'https://files.slack.com/F1_1024.png' },
        { 'id' => 'F2', 'mimetype' => 'image/jpeg', 'url_private' => 'https://files.slack.com/F2.jpg' },
        { 'id' => 'F3', 'mimetype' => 'application/pdf', 'url_private' => 'https://files.slack.com/F3.pdf' }
      ]

      expect(described_class.from_slack_files(files)).to eq(
        [{ 'id' => 'F1', 'url' => 'https://files.slack.com/F1_1024.png' },
         { 'id' => 'F2', 'url' => 'https://files.slack.com/F2.jpg' }]
      )
    end

    it 'returns an empty list for a message without files' do
      expect(described_class.from_slack_files(nil)).to eq([])
    end
  end

  describe '.data_url' do
    subject { described_class.data_url('https://files.slack.com/F1.png', 'xoxb-token') }

    let(:response) do
      instance_double(Faraday::Response, success?: true, body: 'PNG', headers: { 'content-type' => content_type })
    end
    let(:content_type) { 'image/png' }

    before { allow(Faraday).to receive(:get).and_return(response) }

    it 'downloads the image with the bot token' do
      expect(subject).to eq("data:image/png;base64,#{Base64.strict_encode64('PNG')}")
      expect(Faraday).to have_received(:get)
        .with('https://files.slack.com/F1.png', nil, 'Authorization' => 'Bearer xoxb-token')
    end

    context 'when Slack answers with its sign-in page, as it does without files:read' do
      let(:content_type) { 'text/html; charset=utf-8' }

      it { is_expected.to be_nil }
    end

    context 'when the image is in a format OpenAI does not read' do
      let(:content_type) { 'image/heic' }

      it { is_expected.to be_nil }
    end

    context 'when the download fails' do
      before { allow(Faraday).to receive(:get).and_raise(Faraday::ConnectionFailed, 'down') }

      it { is_expected.to be_nil }
    end
  end
end
