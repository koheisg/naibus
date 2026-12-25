# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Top', type: :request do
  def authorize_params
    get root_path
    href = Nokogiri::HTML(response.body).at_css('a[href^="https://slack.com/oauth/v2/authorize"]')['href']
    Rack::Utils.parse_query(URI(href).query)
  end

  around do |example|
    original = ENV.fetch('SLACK_REDIRECT_URI', nil)
    example.run
  ensure
    ENV['SLACK_REDIRECT_URI'] = original
  end

  it 'links to Slack with the configured redirect URI' do
    ENV['SLACK_REDIRECT_URI'] = 'https://naibus.example.com/slack/auth/callback'

    expect(authorize_params).to eq(
      'scope' => 'app_mentions:read,channels:history,chat:write,chat:write.public,files:read,reactions:read',
      'user_scope' => '',
      'redirect_uri' => 'https://naibus.example.com/slack/auth/callback',
      'client_id' => '2840256613.4667501395478'
    )
  end

  it 'omits redirect_uri when it is not configured' do
    ENV['SLACK_REDIRECT_URI'] = nil

    expect(authorize_params).not_to have_key('redirect_uri')
  end
end
