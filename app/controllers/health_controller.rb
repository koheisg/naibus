# frozen_string_literal: true

class HealthController < ActionController::API
  # For Render's Health Check Path. Checks configuration only: Render restarts
  # instances that keep failing, which would not fix a database or Redis outage.
  def show
    missing_env = HealthCheck.missing_env
    render_health(missing_env.empty?, missing_env:)
  end

  # For checking a deployment by hand.
  def details
    missing_env = HealthCheck.missing_env
    dependencies = HealthCheck.dependencies
    worker_processes = HealthCheck.worker_processes if dependencies[:redis]
    render_health(missing_env.empty? && dependencies.values.all?,
                  missing_env:, dependencies:, worker_processes:)
  end

  private

  def render_health(healthy, **body)
    render json: { status: healthy ? 'ok' : 'error', commit: HealthCheck.commit, **body },
           status: healthy ? :ok : :service_unavailable
  end
end
