# frozen_string_literal: true

class SlackRetriveConversationJob < ApplicationJob
  def perform(workspace, channel_code, ts)
    Slack.configure do |config|
      config.token = workspace.access_token
    end

    item = Slack::Web::Client.new.conversations_history(channel: channel_code,
                                                        latest: ts,
                                                        inclusive: true,
                                                        limit: 1)

    return unless item['ok']

    message_item = item['messages'][0]

    thread = ChatThread.find_in_thread(workspace.workspace_code, ts)

    if thread.blank?
      thread = ChatThread.new(message_code: message_item[:client_msg_id] || "ts-#{ts}",
                              role: :user,
                              team_code: workspace.workspace_code,
                              channel_code:,
                              ts_code: ts,
                              message: message_item['text'].to_s.gsub(/<@.*?>/, '').strip,
                              images: SlackImage.from_slack_files(message_item['files']))
      thread.save
    end

    SlackAppMentionJob.perform_later(workspace, thread)
  end
end
