# frozen_string_literal: true

namespace :smoke_test do
  desc 'Check OpenAI and Slack for every workspace with an OpenAI key, now'
  task run: :environment do
    commit = HealthCheck.commit.to_s
    workspaces = Workspace.with_open_ai_key
    failed = workspaces.reject { |workspace| SmokeTestJob.new.perform(workspace, commit) }

    puts "Smoke test: #{workspaces.size - failed.size} passed, #{failed.size} failed (commit #{commit.presence || '-'})"
    exit 1 if failed.any?
  end
end
