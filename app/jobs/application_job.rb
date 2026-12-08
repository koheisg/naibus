# frozen_string_literal: true

class ApplicationJob < ActiveJob::Base
  # Solid Queue does not retry failed jobs by itself, unlike Sidekiq before it.
  # Retry a few times over about 6 minutes for brief Slack or OpenAI outages;
  # a reply that comes later than that is no longer useful.
  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  # Most jobs are safe to ignore if the underlying records are no longer available
  # discard_on ActiveJob::DeserializationError
end
