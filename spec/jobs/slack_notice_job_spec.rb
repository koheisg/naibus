# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SlackNoticeJob, type: :job do
  let(:workspace) { create(:workspace, access_token: 'xoxb-1') }
  let(:thread) { create(:chat_thread, channel_code: 'C123', ts_code: '12345') }
  let(:slack_client) { instance_double(Slack::Web::Client, chat_postMessage: nil) }

  it 'posts to the thread with the workspace token and saves nothing' do
    allow(Slack::Web::Client).to receive(:new).with(token: 'xoxb-1').and_return(slack_client)
    thread

    expect { described_class.perform_now(workspace, thread, 'notice') }.not_to change(ChatThread, :count)
    expect(slack_client).to have_received(:chat_postMessage)
      .with(text: 'notice', channel: 'C123', thread_ts: '12345')
  end
end
