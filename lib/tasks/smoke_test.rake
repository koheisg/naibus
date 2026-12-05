# frozen_string_literal: true

namespace :smoke_test do
  desc 'Check OpenAI and Slack for every workspace with an OpenAI key, now'
  task run: :environment do
    commit = HealthCheck.commit.to_s
    workspaces = Workspace.where.not(open_ai_access_token: [nil, '']).order(:id)
    failed = workspaces.reject { |workspace| SmokeTestJob.new.perform(workspace, commit) }

    puts "Smoke test: #{workspaces.size - failed.size} passed, #{failed.size} failed (commit #{commit.presence || '-'})"
    exit 1 if failed.any?
  end
end
