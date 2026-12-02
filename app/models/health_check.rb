# frozen_string_literal: true

require 'sidekiq/api'

# Reports whether this deployment can do its job. The result is public, so it
# contains only names and counts, never configuration values or error messages.
class HealthCheck
  REQUIRED_ENV = %w[
    DATABASE_URL
    REDIS_URL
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
      redis: check(:redis) { Sidekiq.redis { |connection| connection.call('PING') } == 'PONG' },
      worker: check(:worker) { worker_processes.positive? }
    }
  end

  def self.worker_processes
    Sidekiq::ProcessSet.new.size
  end

  def self.check(name)
    yield
  rescue StandardError => e
    Rails.logger.error("Health check failed: #{name}: #{e.class}")
    false
  end
  private_class_method :check
end
