# frozen_string_literal: true

class HealthController < ActionController::API
  # For the warmer and for checking the configuration. It does not touch
  # DynamoDB or SQS, so that it stays cheap.
  def show
    missing_env = HealthCheck.missing_env
    render_health(missing_env.empty?, missing_env:)
  end

  # For checking a deployment by hand.
  def details
    missing_env = HealthCheck.missing_env
    dependencies = HealthCheck.dependencies
    queued_jobs = HealthCheck.queued_jobs if dependencies[:queue]
    render_health(missing_env.empty? && dependencies.values.all?,
                  missing_env:, dependencies:, queued_jobs:)
  end

  private

  def render_health(healthy, **body)
    render json: { status: healthy ? 'ok' : 'error', commit: HealthCheck.commit, **body },
           status: healthy ? :ok : :service_unavailable
  end
end
