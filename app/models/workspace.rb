# frozen_string_literal: true

class Workspace < ApplicationRecord
  validates :workspace_code, presence: true, uniqueness: true
  validates :access_token, presence: true
  enum :open_ai_model, ['gpt-5-nano', 'gpt-5-mini']

  # Human-readable identifier: the Slack team name when known,
  # otherwise the raw team id (workspace_code).
  def display_name
    name.presence || workspace_code
  end

  # Fetches the team name from Slack's team.info API and saves it.
  # Returns the fetched name, or nil when the API call fails.
  # Never raises, so callers can use it without breaking their flow.
  def fetch_name_from_slack
    Slack.configure do |config|
      config.token = access_token
    end
    team_name = Slack::Web::Client.new.team_info.dig('team', 'name')
    update!(name: team_name) if team_name.present?
    team_name.presence
  rescue StandardError => e
    Rails.logger.warn("Failed to fetch workspace name for #{workspace_code}: #{e.class}: #{e.message}")
    nil
  end

  # Lazily fills in the name from Slack when it has not been fetched yet.
  def ensure_name
    fetch_name_from_slack if name.blank?
    name
  end
end
