# frozen_string_literal: true

module SlackHelper
  SLACK_CLIENT_ID = '2840256613.4667501395478'
  SLACK_SCOPES = %w[app_mentions:read channels:history chat:write chat:write.public files:read reactions:read].freeze

  # redirect_uri must match the one SlackController#auth_callback sends when it
  # exchanges the code, so both read SLACK_REDIRECT_URI.
  def slack_authorize_url
    query = {
      scope: SLACK_SCOPES.join(','),
      user_scope: '',
      redirect_uri: ENV['SLACK_REDIRECT_URI'].presence,
      client_id: SLACK_CLIENT_ID
    }.compact.to_query
    "https://slack.com/oauth/v2/authorize?#{query}"
  end
end
