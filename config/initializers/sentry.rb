# frozen_string_literal: true

Sentry.init do |config|
  config.dsn = ENV['SENTRY_DSN']
  config.environment = ENV.fetch('SENTRY_ENVIRONMENT', Rails.env)
  config.enabled_environments = ENV.fetch('SENTRY_ENABLED_ENVIRONMENTS', 'production')
                                   .split(',')
                                   .map(&:strip)
  config.send_default_pii = false
  # Send only what the app passes to Sentry.logger. Automatic Rails logs could
  # include Slack messages.
  config.rails.structured_logging.enabled = false
  # On Lambda the process is frozen between invocations, so send events from
  # the request itself instead of a background thread.
  config.background_worker_threads = 0 if ENV['AWS_LAMBDA_FUNCTION_NAME']
  config.traces_sample_rate = ENV.fetch('SENTRY_TRACES_SAMPLE_RATE', '0.1').to_f
  # The warmer calls /healthz every 5 minutes, which would use up the trace quota.
  config.before_send_transaction = lambda do |event, _hint|
    event unless event.transaction == 'HealthController#show'
  end
end
