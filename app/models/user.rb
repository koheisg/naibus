# frozen_string_literal: true

# A Slack member who installed naibus in their workspace.
class User
  include Dynamoid::Document

  table name: :users, key: :workspace_code
  range :slack_user_id, :string
end
