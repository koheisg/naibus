# frozen_string_literal: true

class ChatThread < ApplicationRecord
  has_many :ref_urls
  belongs_to :workspace, foreign_key: :team_code, primary_key: :workspace_code,
                         optional: true, inverse_of: false

  enum :role, { user: 0, assistant: 1 }
end
