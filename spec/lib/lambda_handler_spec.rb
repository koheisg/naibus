# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/lambda_handler')

RSpec.describe LambdaHandler do
  it 'answers the request and then sends what Sentry buffered' do
    allow(Apigatewayv2Rack).to receive(:handle_request).and_return({ 'statusCode' => 200 })
    allow(Sentry.get_current_client).to receive(:flush)

    expect(described_class.invoke(event: {}, context: nil)).to eq('statusCode' => 200)
    expect(Sentry.get_current_client).to have_received(:flush)
  end
end
