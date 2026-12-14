# frozen_string_literal: true

class Workspace
  include Dynamoid::Document
  include DynamoidIdentity

  # OpenAI shut down gpt-5-nano and gpt-5-mini on 2026-12-11; these are the
  # successors OpenAI recommends, in the order the old models were stored.
  OPEN_AI_MODELS = ['gpt-6-luna', 'gpt-6.1-terra'].freeze

  table name: :workspaces, key: :workspace_code
  field :access_token
  field :open_ai_access_token
  field :system_message
  field :open_ai_model, :string, default: OPEN_AI_MODELS.first
  field :name

  validates :workspace_code, presence: true
  validates :access_token, presence: true
  validates :open_ai_model, inclusion: { in: OPEN_AI_MODELS }

  # Same shape as the enum this replaced, for the select boxes.
  def self.open_ai_models
    OPEN_AI_MODELS.index_by(&:itself)
  end

  def self.with_open_ai_key
    all.select { |workspace| workspace.open_ai_access_token.present? }.sort_by(&:workspace_code)
  end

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
    update_attributes!(name: team_name) if team_name.present?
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
