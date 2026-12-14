# frozen_string_literal: true

# Checks that a deployed version can reach OpenAI and Slack with a workspace's
# own credentials. The result goes to Sentry logs. Only in the reply test
# channel does it post to Slack, to check the reply path end to end.
# The web process enqueues it on boot, so it also covers web, the queue and worker.
class SmokeTestJob < ApplicationJob
  # The web and the worker deploy separately. Wait until the worker runs the
  # same commit, so that the result describes the new version of both.
  class WorkerNotUpdated < StandardError; end

  DUPLICATE_WINDOW = 10.minutes

  # naibus posts here on every deploy, and the production jobs answer the post
  # with OpenAI in its thread. Slack sends no app_mention for the app's own
  # posts, so this covers everything but Slack delivering the mention.
  REPLY_TEST_WORKSPACE = 'T02QQ7JJ1'
  REPLY_TEST_CHANNEL = 'C0BJQ3JHSDA'
  REPLY_WAIT = 60.seconds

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

  # Returns whether every check passed. bin/rails smoke_test:run calls it
  # directly to test on demand.
  def perform(workspace, commit)
    raise WorkerNotUpdated if HealthCheck.commit != commit

    results = { openai: check { ask_openai(workspace) }, slack: check { slack_authenticated?(workspace) } }
    if workspace.workspace_code == REPLY_TEST_WORKSPACE
      results[:reply] = check('no reply') { replied_in_thread?(workspace, commit) }
    end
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

  def check(failure = 'empty response')
    yield ? 'ok' : failure
  rescue StandardError => e
    e.class.name
  end

  def ask_openai(workspace)
    OpenAiService.call(messages: [{ role: :user, content: '「OK」とだけ返してください。' }],
                       access_token: workspace.open_ai_access_token,
                       model: workspace.open_ai_model).present?
  end

  def slack_authenticated?(workspace)
    slack_client(workspace).auth_test['ok']
  end

  # Posts a question and runs the same job a mention would, which asks OpenAI
  # and posts the answer in the thread. The post and the answer stay in the
  # channel as a record of the deploy.
  def replied_in_thread?(workspace, commit)
    client = slack_client(workspace)
    text = "疎通確認です（commit=#{commit}）。「OK」とだけ返してください。"
    ts = client.chat_postMessage(channel: REPLY_TEST_CHANNEL, text:)['ts']
    thread = ChatThread.create!(message_code: "smoke-test-#{ts}", role: :user, team_code: workspace.workspace_code,
                                channel_code: REPLY_TEST_CHANNEL, ts_code: ts, message: text)
    SlackAppMentionJob.perform_now(workspace, thread)
    wait_for_reply(client, ts)
  end

  # The answer is posted by SlackResponseJob, which the worker runs next.
  def wait_for_reply(client, ts)
    deadline = REPLY_WAIT.from_now
    loop do
      return true if client.conversations_replies(channel: REPLY_TEST_CHANNEL, ts:)['messages'].size > 1
      return false if Time.current >= deadline

      sleep 5
    end
  end

  def slack_client(workspace)
    Slack::Web::Client.new(token: workspace.access_token, timeout: 10, open_timeout: 10)
  end
end
