# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sentry configuration' do
  it 'sends only explicit logs, never request, SQL or Rails logs' do
    config = Sentry.configuration

    expect(config.rails.structured_logging.enabled?).to be(false)
    expect(config.enabled_patches).not_to include(:logger)
    expect(config.send_default_pii).to be(false)
  end

  # Job arguments and request bodies carry Slack messages.
  it 'collects no job arguments, request bodies or user data' do
    data_collection = Sentry.configuration.data_collection

    expect(data_collection.queues).to be(false)
    expect(data_collection.http_bodies).to eq([])
    expect(data_collection.user_info).to be(false)
  end

  it 'drops traces of the Render health check only' do
    callback = Sentry.configuration.before_send_transaction
    health = instance_double(Sentry::TransactionEvent, transaction: 'HealthController#show')
    slack = instance_double(Sentry::TransactionEvent, transaction: 'SlackController#endpoint')

    expect(callback.call(health, {})).to be_nil
    expect(callback.call(slack, {})).to eq(slack)
  end
end
