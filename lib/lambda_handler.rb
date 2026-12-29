# frozen_string_literal: true

# Entry point of naibus-web on AWS Lambda, behind API Gateway v2.
# forward-cc/infra (naibus-lambda.tf) sets the function's command to
#   ["lib/lambda_handler.LambdaHandler.invoke"]
#
# Only Bundler setup runs during Lambda's Init phase. Rails loads on the first
# request instead, because eager loading can take longer than Init's hard
# 10-second limit.

ENV['RAILS_ENV'] ||= 'production'

# Before anything that can fail, so that a failing boot is logged too.
require_relative 'lambda_runtime_patch'
require_relative '../config/boot'

class LambdaHandler
  def self.invoke(event:, context:)
    @app ||= begin
      require_relative '../config/environment'
      require 'apigatewayv2_rack'
      Rails.application
    end
    Apigatewayv2Rack.handle_request(event:, context:, app: @app)
  ensure
    # Lambda freezes the process as soon as the handler returns, so Sentry's
    # background threads would not get to send the buffered logs and events.
    Sentry.get_current_client&.flush if defined?(Sentry)
  end
end
