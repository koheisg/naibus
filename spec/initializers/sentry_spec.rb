# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Sentry configuration' do
  it 'sends only explicit logs, never request, SQL or Rails logs' do
    config = Sentry.configuration

    expect(config.enable_logs).to be(true)
    expect(config.rails.structured_logging.enabled?).to be(false)
    expect(config.enabled_patches).not_to include(:logger)
    expect(config.send_default_pii).to be(false)
  end
end
