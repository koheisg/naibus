# frozen_string_literal: true

# Posts an operational notice to a Slack thread. The notice is not saved as a
# ChatThread, so it never becomes part of the conversation sent to OpenAI and
# does not stop the mention from being processed again later.
class SlackNoticeJob < ApplicationJob
  def perform(workspace, thread, text)
    Slack::Web::Client.new(token: workspace.access_token)
                      .chat_postMessage(text:, channel: thread.channel_code, thread_ts: thread.ts_code)
  end
end
