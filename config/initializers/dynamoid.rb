# frozen_string_literal: true

# Production tables are made by Terraform (forward-cc/infra, naibus-dynamodb.tf).
# Development and tests use DynamoDB Local and create a table on first save.
Dynamoid.configure do |config|
  config.namespace = ENV.fetch('DYNAMODB_TABLE_PREFIX') { "naibus_#{Rails.env}" }
  config.region = ENV.fetch('AWS_REGION', 'ap-northeast-1')
  config.capacity_mode = :on_demand
  config.timestamps = true
  config.application_timezone = Rails.application.config.time_zone
  # Rails logs every request at debug level; the bodies contain tokens.
  config.logger = nil

  unless Rails.env.production?
    config.endpoint = ENV.fetch('DYNAMODB_ENDPOINT', 'http://localhost:8001')
    config.credentials = Aws::Credentials.new('local', 'local')
  end
  config.create_table_on_save = !Rails.env.production?
end
