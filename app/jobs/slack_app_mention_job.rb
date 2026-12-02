# frozen_string_literal: true

class SlackAppMentionJob < ApplicationJob
  MISSING_KEY_NOTICE = 'OpenAI の API キーが設定されていないため、回答できません。naibus の管理者に連絡してください。'
  INVALID_KEY_NOTICE = 'OpenAI の API キーが無効なため、回答できません。naibus の管理者に連絡してください。'

  def perform(workspace, thread)
    system_message = workspace.system_message || default_system_message
    messages = [{ role: :system,
                  content: format(system_message, current_time:) }]

    thread_messages = ChatThread.where(ts_code: thread.ts_code)
                                .order(:created_at)
                                .map { { role: _1.role.to_s, content: _1.message } }

    messages += thread_messages

    assistant_message = generate_assistant_message(workspace, thread, messages)

    return unless assistant_message

    response_thread = ChatThread.create_or_find_by(message_code: thread.message_code, role: :assistant) do |record|
      record.team_code = thread.team_code
      record.channel_code = thread.channel_code
      record.ts_code = thread.ts_code
      record.message = assistant_message
    end

    SlackResponseJob.perform_later(workspace, response_thread) if response_thread.previously_new_record?
  end

  private

  def generate_assistant_message(workspace, thread, messages)
    access_token = workspace.open_ai_access_token

    if access_token.blank?
      Rails.logger.error("[#{self.class.name}] workspace=#{workspace.workspace_code}: " \
                         'OpenAI access token is not set; skipping response generation')
      Sentry.logger.error('OpenAI access token is not set', workspace_code: workspace.workspace_code)
      SlackNoticeJob.perform_later(workspace, thread, MISSING_KEY_NOTICE)
      return
    end

    model = workspace.open_ai_model
    OpenAiService.call(messages:, access_token:, model:)
  rescue Faraday::UnauthorizedError => e
    # A 401 means the workspace's OpenAI API key is invalid. Retrying will not
    # fix it, so log which workspace is affected and tell the user in the thread.
    Rails.logger.error("[#{self.class.name}] workspace=#{workspace.workspace_code}: " \
                       "OpenAI authentication failed (#{e.class}); skipping response generation")
    Sentry.logger.error('OpenAI authentication failed', workspace_code: workspace.workspace_code)
    SlackNoticeJob.perform_later(workspace, thread, INVALID_KEY_NOTICE)
    nil
  end

  def current_time
    Time.current.in_time_zone('Tokyo').strftime('%Y年%m月%d日 %H時%M分%S秒')
  end

  def default_system_message
    <<~TEXT
    あなたはSlackにインストールされてるチャットボットして振る舞ってください。
    現在時刻は#{current_time}です。
    TEXT
  end
end
