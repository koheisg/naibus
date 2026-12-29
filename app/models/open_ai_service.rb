# frozen_string_literal: true

class OpenAiService
  # Models that get the built-in web_search tool. OpenAI's model pages list
  # web_search as supported through the Responses API for both models.
  WEB_SEARCH_MODELS = ['gpt-6-luna', 'gpt-6.1-terra'].freeze
  DESCRIBE_IMAGES_INSTRUCTIONS = <<~TEXT
    添付された画像の内容を、画像を見ていない人が後の会話で参照できるように、日本語で詳しく書き出してください。
    画像の中の文字は、できるだけそのまま書き写してください。
  TEXT

  def self.call(messages:, access_token:, model: 'gpt-6-luna')
    system_message = messages.find { _1[:role].to_s == 'system' }
    input = messages.reject { _1[:role].to_s == 'system' }
                    .map { { role: _1[:role].to_s, content: _1[:content] } }

    create_response(access_token:, model:, instructions: system_message&.fetch(:content, nil), input:,
                    tools: web_search_tools(model))
  end

  # Writes down what the images show, so later replies can send the text
  # instead of the images.
  def self.describe_images(data_urls:, access_token:, model: 'gpt-6-luna')
    input = [{ role: 'user', content: data_urls.map { { type: 'input_image', image_url: _1 } } }]
    create_response(access_token:, model:, instructions: DESCRIBE_IMAGES_INSTRUCTIONS, input:)
  end

  def self.create_response(access_token:, model:, instructions:, input:, tools: nil)
    client = OpenAI::Client.new(access_token:, request_timeout: 100_000)
    response = client.responses.create(parameters: { model:, instructions:, input:, tools: }.compact)
    extract_text(response)
  end

  def self.web_search_tools(model)
    [{ type: 'web_search' }] if WEB_SEARCH_MODELS.include?(model)
  end

  def self.extract_text(response)
    response['output']
      &.find { _1['type'] == 'message' }
      &.dig('content')
      &.find { _1['type'] == 'output_text' }
      &.dig('text')
  end
end
