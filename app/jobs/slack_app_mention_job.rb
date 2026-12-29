# frozen_string_literal: true

class SlackAppMentionJob < ApplicationJob
  MISSING_KEY_NOTICE = 'OpenAI の API キーが設定されていないため、回答できません。naibus の管理者に連絡してください。'
  INVALID_KEY_NOTICE = 'OpenAI の API キーが無効なため、回答できません。naibus の管理者に連絡してください。'
  EMPTY_NOTICE = 'どうしましたか？聞きたいことを書いて、もう一度メンションしてください。'
  # Tells OpenAI an image was attached but could not be read, so it does not
  # answer as if there were no image.
  UNREADABLE_IMAGE_NOTE = '（添付画像を読み込めませんでした。naibus に files:read 権限がない場合は、naibus を Slack に再インストールする必要があります）'
  IMAGE_DESCRIPTION_HEADING = '（添付画像の内容）'

  def perform(workspace, thread)
    access_token = workspace.open_ai_access_token
    if access_token.blank?
      Rails.logger.error("[#{self.class.name}] workspace=#{workspace.workspace_code}: " \
                         'OpenAI access token is not set; skipping response generation')
      Sentry.logger.error('OpenAI access token is not set', workspace_code: workspace.workspace_code)
      SlackNoticeJob.perform_later(workspace, thread, MISSING_KEY_NOTICE)
      return
    end

    thread_messages = ChatThread.in_thread(thread.ts_code).filter_map do |chat_thread|
      current = chat_thread.user? && chat_thread.message_code == thread.message_code
      openai_message(workspace, chat_thread, current:)
    end

    # OpenAI rejects a message without content, for example a bare mention.
    if thread_messages.empty?
      SlackNoticeJob.perform_later(workspace, thread, EMPTY_NOTICE)
      return
    end

    system_message = workspace.system_message || default_system_message
    messages = [{ role: :system, content: format(system_message, current_time:) }] + thread_messages
    assistant_message = OpenAiService.call(messages:, access_token:, model: workspace.open_ai_model)

    return unless assistant_message

    response_thread = ChatThread.new(message_code: thread.message_code, role: :assistant,
                                     team_code: thread.team_code, channel_code: thread.channel_code,
                                     ts_code: thread.ts_code, message: assistant_message)
    # A retried job finds the answer already saved and does not post it again.
    response_thread.save!
    SlackResponseJob.perform_later(workspace, response_thread)
  rescue Faraday::UnauthorizedError => e
    # A 401 means the workspace's OpenAI API key is invalid. Retrying will not
    # fix it, so log which workspace is affected and tell the user in the thread.
    Rails.logger.error("[#{self.class.name}] workspace=#{workspace.workspace_code}: " \
                       "OpenAI authentication failed (#{e.class}); skipping response generation")
    Sentry.logger.error('OpenAI authentication failed', workspace_code: workspace.workspace_code)
    SlackNoticeJob.perform_later(workspace, thread, INVALID_KEY_NOTICE)
  rescue Dynamoid::Errors::RecordNotUnique
    nil
  end

  private

  # The message as OpenAI input, or nil when there is nothing to send. The
  # images of the message being answered go to OpenAI as images. Earlier
  # images go as the text description made of them once, so they are not
  # downloaded and sent again on every reply in the thread.
  def openai_message(workspace, chat_thread, current:)
    role = chat_thread.role.to_s
    text = chat_thread.message.to_s.strip
    images = chat_thread.user? ? Array(chat_thread.images) : []
    return (text.present? ? { role:, content: text } : nil) if images.empty?
    return earlier_image_message(workspace, chat_thread, text) unless current

    data_urls = image_data_urls(workspace, images)
    content = []
    content << { type: 'input_text', text: } if text.present?
    content << { type: 'input_text', text: UNREADABLE_IMAGE_NOTE } if data_urls.include?(nil)
    content += data_urls.compact.map { { type: 'input_image', image_url: _1 } }
    { role:, content: }
  end

  def earlier_image_message(workspace, chat_thread, text)
    description = chat_thread.image_description.presence || describe_images(workspace, chat_thread)
    note = description ? "#{IMAGE_DESCRIPTION_HEADING}\n#{description}" : UNREADABLE_IMAGE_NOTE
    { role: chat_thread.role.to_s, content: [text.presence, note].compact.join("\n\n") }
  end

  # Asks OpenAI once to write down what the images show, and saves it.
  def describe_images(workspace, chat_thread)
    data_urls = image_data_urls(workspace, chat_thread.images).compact
    return if data_urls.empty?

    description = OpenAiService.describe_images(data_urls:, access_token: workspace.open_ai_access_token,
                                                model: workspace.open_ai_model)
    return if description.blank?

    chat_thread.update_attributes!(image_description: description)
    description
  end

  def image_data_urls(workspace, images)
    data_urls = Array(images).map { SlackImage.data_url(_1.to_h.stringify_keys['url'], workspace.access_token) }
    if data_urls.include?(nil)
      Sentry.logger.warn('Slack image could not be read', workspace_code: workspace.workspace_code)
    end
    data_urls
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
