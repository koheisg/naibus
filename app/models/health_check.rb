# frozen_string_literal: true

# Reports whether this deployment can do its job. The result is public, so it
# contains only names and counts, never configuration values or error messages.
class HealthCheck
  REQUIRED_ENV = %w[
    DATABASE_URL
    SLACK_CLIENT_ID
    SLACK_CLIENT_SECRET
    SLACK_REDIRECT_URI
    SLACK_SIGNING_SECRET
  ].freeze

  def self.missing_env
    REQUIRED_ENV.select { |name| ENV[name].blank? }
  end

  def self.commit
    ENV['RENDER_GIT_COMMIT'].presence&.first(7)
  end

  # Each value is true when the dependency works.
  def self.dependencies
    {
      database: check(:database) { ActiveRecord::Base.connection.select_value('SELECT 1') == 1 },
      worker: check(:worker) { worker_processes.positive? }
    }
  end

  # Solid Queue workers record a heartbeat in the database. Count those that
  # are still alive; stopped ones are pruned only after a while.
  def self.worker_processes
    SolidQueue::Process.where(kind: 'Worker')
                       .where(last_heartbeat_at: SolidQueue.process_alive_threshold.ago..)
                       .count
  end

  def self.check(name)
    yield
  rescue StandardError => e
    Rails.logger.error("Health check failed: #{name}: #{e.class}")
    false
  end
  private_class_method :check
end
