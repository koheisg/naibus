# frozen_string_literal: true

class SlackAppMentionJob < ApplicationJob
  MISSING_KEY_NOTICE = 'OpenAI の API キーが設定されていないため、回答できません。naibus の管理者に連絡してください。'
  INVALID_KEY_NOTICE = 'OpenAI の API キーが無効なため、回答できません。naibus の管理者に連絡してください。'
  EMPTY_NOTICE = 'メッセージが空のため、回答できません。質問を書いてもう一度メンションしてください。'
  # Tells OpenAI an image was attached but could not be read, so it does not
  # answer as if there were no image.
  UNREADABLE_IMAGE_NOTE = '（添付画像を読み込めませんでした。naibus に files:read 権限がない場合は、naibus を Slack に再インストールする必要があります）'

  def perform(workspace, thread)
    system_message = workspace.system_message || default_system_message
    messages = [{ role: :system,
                  content: format(system_message, current_time:) }]

    thread_messages = ChatThread.in_thread(thread.ts_code).filter_map { openai_message(workspace, _1) }

    # OpenAI rejects a message without content, for example a bare mention.
    if thread_messages.empty?
      SlackNoticeJob.perform_later(workspace, thread, EMPTY_NOTICE)
      return
    end

    messages += thread_messages

    assistant_message = generate_assistant_message(workspace, thread, messages)

    return unless assistant_message

    response_thread = ChatThread.new(message_code: thread.message_code, role: :assistant,
                                     team_code: thread.team_code, channel_code: thread.channel_code,
                                     ts_code: thread.ts_code, message: assistant_message)
    # A retried job finds the answer already saved and does not post it again.
    response_thread.save!
    SlackResponseJob.perform_later(workspace, response_thread)
  rescue Dynamoid::Errors::RecordNotUnique
    nil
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

  # The message as OpenAI input: text, plus the attached images for a user's
  # message. Returns nil when there is nothing to send.
  def openai_message(workspace, chat_thread)
    role = chat_thread.role.to_s
    text = chat_thread.message.to_s.strip
    images = chat_thread.user? ? Array(chat_thread.images) : []
    return (text.present? ? { role:, content: text } : nil) if images.empty?

    data_urls = images.map { SlackImage.data_url(_1.to_h.stringify_keys['url'], workspace.access_token) }
    if data_urls.include?(nil)
      Sentry.logger.warn('Slack image could not be read', workspace_code: workspace.workspace_code)
    end

    content = []
    content << { type: 'input_text', text: } if text.present?
    content << { type: 'input_text', text: UNREADABLE_IMAGE_NOTE } if data_urls.include?(nil)
    content += data_urls.compact.map { { type: 'input_image', image_url: _1 } }
    { role:, content: }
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
