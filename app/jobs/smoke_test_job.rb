# frozen_string_literal: true

# Checks that a deployed version can reach OpenAI and Slack with a workspace's
# own credentials. The result goes to Sentry logs. Only in the reply test
# channel does it post to Slack, to check the reply path end to end.
# The deploy workflow enqueues it, so it also covers the queue and naibus-jobs.
class SmokeTestJob < ApplicationJob
  # naibus-web and naibus-jobs are updated one after the other. Wait until the
  # job runs the new commit, so that the result describes the new version.
  class WorkerNotUpdated < StandardError; end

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

  # The deploy workflow invokes naibus-jobs once with the new commit, and
  # lib/lambda_job_handler.rb calls this.
  def self.enqueue_all(commit)
    Workspace.with_open_ai_key.each { |workspace| perform_later(workspace, commit) }
  end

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

    # CloudWatch Logs keeps the stdout log too, so the result can be read there.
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
