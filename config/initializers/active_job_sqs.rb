# frozen_string_literal: true

# Production enqueues jobs on SQS (forward-cc/infra, naibus-sqs.tf), and
# naibus-jobs runs them (lib/lambda_job_handler.rb).
if Rails.env.production?
  Aws::ActiveJob::SQS.configure do |config|
    config.queues = { default: { url: ENV.fetch('SQS_QUEUE_URL', nil) } }
  end
end
