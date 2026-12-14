# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/lambda_job_handler')

RSpec.describe LambdaJobHandler do
  it 'enqueues the smoke test when the deploy workflow invokes it' do
    allow(SmokeTestJob).to receive(:enqueue_all)

    described_class.invoke(event: { 'smoke_test' => 'abcdef1' }, context: nil)

    expect(SmokeTestJob).to have_received(:enqueue_all).with('abcdef1')
  end

  it 'runs the jobs SQS delivers' do
    event = { 'Records' => [] }
    allow(Aws::ActiveJob::SQS::LambdaHandler).to receive(:job_handler)

    described_class.invoke(event:, context: nil)

    expect(Aws::ActiveJob::SQS::LambdaHandler).to have_received(:job_handler).with(event:, context: nil)
  end
end
