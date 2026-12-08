# frozen_string_literal: true

# Checks that a deployed version can reach OpenAI and Slack with a workspace's
# own credentials. Posts nothing to Slack: the result goes to Sentry logs.
# The web process enqueues it on boot, so it also covers web, the queue and worker.
class SmokeTestJob < ApplicationJob
  # The web and the worker deploy separately. Wait until the worker runs the
  # same commit, so that the result describes the new version of both.
  class WorkerNotUpdated < StandardError; end

  DUPLICATE_WINDOW = 10.minutes

  retry_on WorkerNotUpdated, wait: 30.seconds, attempts: 40 do |job, _error|
    Sentry.logger.error('Smoke test gave up waiting for the worker',
                        expected: job.arguments.last, worker: HealthCheck.commit.to_s)
  end

  # Never raises: the test must not stop the web process from booting.
  def self.enqueue_on_boot
    commit = HealthCheck.commit
    return if commit.blank? || HealthCheck.missing_env.any?

    workspaces = Workspace.where.not(open_ai_access_token: [nil, '']).to_a
    return if workspaces.empty? || !first_boot?(commit)

    workspaces.each { |workspace| perform_later(workspace, commit) }
  rescue StandardError => e
    Rails.logger.error("Failed to enqueue the smoke test: #{e.class}: #{e.message}")
    Sentry.logger.error('Failed to enqueue the smoke test', reason: e.class.name)
  end

  # Limits a web process that keeps restarting to one test per window. Solid
  # Queue keeps finished jobs for a day, so the jobs table tells whether a
  # test for this commit was enqueued recently.
  def self.first_boot?(commit)
    !SolidQueue::Job.where(class_name: name, created_at: DUPLICATE_WINDOW.ago..)
                    .where('arguments LIKE ?', "%#{commit}%")
                    .exists?
  end
  private_class_method :first_boot?

  # Returns whether both checks passed. bin/rails smoke_test:run calls it
  # directly to test on demand.
  def perform(workspace, commit)
    raise WorkerNotUpdated if HealthCheck.commit != commit

    results = { openai: check { ask_openai(workspace) }, slack: check { slack_authenticated?(workspace) } }
    attributes = { workspace_code: workspace.workspace_code, commit:, **results }
    passed = results.values.all?('ok')
    message = passed ? 'Smoke test passed' : 'Smoke test failed'

    # Render keeps the stdout log too, so the result can be read there.
    Rails.logger.public_send(passed ? :info : :error,
                             "#{message} #{attributes.map { |key, value| "#{key}=#{value}" }.join(' ')}")
    Sentry.logger.public_send(passed ? :info : :error, message, **attributes)
    passed
  end

  private

  def check
    yield ? 'ok' : 'empty response'
  rescue StandardError => e
    e.class.name
  end

  def ask_openai(workspace)
    OpenAiService.call(messages: [{ role: :user, content: '「OK」とだけ返してください。' }],
                       access_token: workspace.open_ai_access_token,
                       model: workspace.open_ai_model).present?
  end

  def slack_authenticated?(workspace)
    Slack::Web::Client.new(token: workspace.access_token, timeout: 10, open_timeout: 10).auth_test['ok']
  end
end
