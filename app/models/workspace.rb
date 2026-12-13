# frozen_string_literal: true

class Workspace < ApplicationRecord
  validates :workspace_code, presence: true, uniqueness: true
  validates :access_token, presence: true
  # Stored as the index. OpenAI shut down gpt-5-nano (0) and gpt-5-mini (1) on
  # 2026-12-11, so each index now names the successor OpenAI recommends.
  enum :open_ai_model, ['gpt-6-luna', 'gpt-6.1-terra']

  # Human-readable identifier: the Slack team name when known,
  # otherwise the raw team id (workspace_code).
  def display_name
    name.presence || workspace_code
  end

  # Fetches the team name from Slack's auth.test API and saves it.
  # auth.test needs no scope, unlike team.info, which requires team:read.
  # Returns the fetched name, or nil when the API call fails.
  # Never raises, so callers can use it without breaking their flow.
  def fetch_name_from_slack
    client = Slack::Web::Client.new(token: access_token, timeout: 3, open_timeout: 3)
    team_name = client.auth_test['team']
    update!(name: team_name) if team_name.present?
    team_name.presence
  rescue StandardError => e
    Rails.logger.warn("Failed to fetch workspace name for #{workspace_code}: #{e.class}: #{e.message}")
    Sentry.logger.warn('Failed to fetch workspace name', workspace_code:, reason: e.class.name)
    nil
  end

  # Lazily fills in the name from Slack when it has not been fetched yet.
  def ensure_name
    fetch_name_from_slack if name.blank?
    name
  end
end
