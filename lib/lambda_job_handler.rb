# frozen_string_literal: true

# Entry point of naibus-jobs on AWS Lambda. forward-cc/infra
# (naibus-lambda.tf) sets the function's command to
#   ["lib/lambda_job_handler.LambdaJobHandler.invoke"]
#
# SQS delivers jobs here one at a time. The deploy workflow also invokes the
# function directly with { "smoke_test": "<commit>" } to enqueue the smoke
# test. Rails loads on the first invocation, as in lib/lambda_handler.rb.

ENV['RAILS_ENV'] ||= 'production'

# Before anything that can fail, so that a failing boot is logged too.
require_relative 'lambda_runtime_patch'
require_relative '../config/boot'

class LambdaJobHandler
  def self.invoke(event:, context:)
    @loaded ||= begin
      require_relative '../config/environment'
      require 'aws/active_job/sqs/lambda_handler'
      true
    end

    if event.key?('smoke_test')
      # The caller receives the return value. Return a count, not the
      # workspaces, which carry their Slack and OpenAI tokens.
      { 'enqueued' => SmokeTestJob.enqueue_all(event['smoke_test']).size }
    else
      Aws::ActiveJob::SQS::LambdaHandler.job_handler(event:, context:)
    end
  ensure
    # Lambda freezes the process as soon as the handler returns, so Sentry's
    # background threads would not get to send the buffered logs and events.
    Sentry.get_current_client&.flush if defined?(Sentry)
  end
end
