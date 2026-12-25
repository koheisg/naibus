# frozen_string_literal: true

# An image attached to a Slack message. Slack serves files only to requests
# with a token that has the files:read scope, so naibus downloads the image
# and passes it to OpenAI as a data URL.
class SlackImage
  # Image formats the OpenAI Responses API accepts.
  SUPPORTED_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  # Smaller renditions first: they are enough to read the image and keep the
  # request small. Slack only creates the ones smaller than the original.
  URL_KEYS = %w[thumb_1024 thumb_960 thumb_800 thumb_720 url_private].freeze

  # The attached images of a Slack message, from its `files`, reduced to what
  # is needed to download them later.
  def self.from_slack_files(files)
    Array(files).filter_map do |file|
      file = file.to_h.stringify_keys
      next unless file['mimetype'].to_s.start_with?('image/')

      { 'id' => file['id'], 'url' => file.values_at(*URL_KEYS).compact.first }
    end
  end

  # Returns the image as a data URL, or nil when it cannot be downloaded or is
  # in a format OpenAI does not read. Without files:read Slack answers with an
  # HTML sign-in page instead of the image.
  def self.data_url(url, token)
    return if url.blank?

    response = Faraday.get(url, nil, 'Authorization' => "Bearer #{token}") do |request|
      request.options.timeout = 10
    end
    type = response.headers['content-type'].to_s.split(';').first
    return unless response.success? && SUPPORTED_TYPES.include?(type)

    "data:#{type};base64,#{Base64.strict_encode64(response.body)}"
  rescue Faraday::Error
    nil
  end
end
