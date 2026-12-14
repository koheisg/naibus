# frozen_string_literal: true

# Reports whether this deployment can do its job. The result is public, so it
# contains only names and counts, never configuration values or error messages.
class HealthCheck
  REQUIRED_ENV = %w[
    DYNAMODB_TABLE_PREFIX
    SQS_QUEUE_URL
    SLACK_CLIENT_ID
    SLACK_CLIENT_SECRET
    SLACK_REDIRECT_URI
    SLACK_SIGNING_SECRET
  ].freeze

  def self.missing_env
    REQUIRED_ENV.select { |name| ENV[name].blank? }
  end

  # The deploy workflow bakes the commit into the image.
  def self.commit
    ENV['GIT_COMMIT'].presence&.first(7)
  end

  # Each value is true when the dependency works.
  def self.dependencies
    {
      database: check(:database) { Dynamoid.adapter.client.describe_table(table_name: Workspace.table_name).table },
      queue: check(:queue) { queued_jobs }
    }
  end

  # Jobs waiting in the queue. naibus-jobs takes them as they arrive, so a
  # growing number means it is failing.
  def self.queued_jobs
    Aws::ActiveJob::SQS.config.client
                       .get_queue_attributes(queue_url: ENV.fetch('SQS_QUEUE_URL'),
                                             attribute_names: ['ApproximateNumberOfMessages'])
                       .attributes['ApproximateNumberOfMessages'].to_i
  end

  def self.check(name)
    yield
    true
  rescue StandardError => e
    Rails.logger.error("Health check failed: #{name}: #{e.class}")
    false
  end
  private_class_method :check
end
