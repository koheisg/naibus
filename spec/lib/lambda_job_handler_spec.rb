# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/lambda_job_handler')

RSpec.describe LambdaJobHandler do
  it 'enqueues the smoke test when the deploy workflow invokes it, and returns only the count' do
    create(:workspace, open_ai_access_token: 'sk-secret')

    result = described_class.invoke(event: { 'smoke_test' => 'abcdef1' }, context: nil)

    expect(SmokeTestJob).to have_been_enqueued.once.with(Workspace.first, 'abcdef1')
    expect(result).to eq('enqueued' => 1)
  end

  it 'runs the jobs SQS delivers' do
    event = { 'Records' => [] }
    allow(Aws::ActiveJob::SQS::LambdaHandler).to receive(:job_handler)

    described_class.invoke(event:, context: nil)

    expect(Aws::ActiveJob::SQS::LambdaHandler).to have_received(:job_handler).with(event:, context: nil)
  end

  it 'sends what Sentry buffered before Lambda freezes the process, even when the job fails' do
    allow(Aws::ActiveJob::SQS::LambdaHandler).to receive(:job_handler).and_raise('job failed')
    allow(Sentry.get_current_client).to receive(:flush)

    expect { described_class.invoke(event: { 'Records' => [] }, context: nil) }.to raise_error('job failed')
    expect(Sentry.get_current_client).to have_received(:flush)
  end
end
