# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Parameter filtering' do
  it 'removes conversation content but keeps what identifies the event' do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    event = { 'type' => 'app_mention', 'channel' => 'C1', 'text' => 'private',
              'blocks' => [{ 'elements' => [{ 'text' => 'private' }] }] }

    filtered = filter.filter('event' => event, 'chat_thread' => { 'message' => 'private', 'message_code' => 'm1' })

    expect(filtered.to_s).not_to include('private')
    expect(filtered['event']).to include('type' => 'app_mention', 'channel' => 'C1')
    expect(filtered['chat_thread']).to include('message_code' => 'm1')
  end
end
