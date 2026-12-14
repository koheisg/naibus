# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Health', type: :request do
  let(:env) { HealthCheck::REQUIRED_ENV.index_with { 'secret-value' }.merge('GIT_COMMIT' => 'abcdef1234567') }
  let(:json) { response.parsed_body }

  around do |example|
    original = ENV.to_h
    example.run
  ensure
    ENV.replace(original)
  end

  before { ENV.update(env) }

  describe 'GET /healthz' do
    it 'returns 200 with the commit and no configuration values' do
      get '/healthz'

      expect(response).to have_http_status(:ok)
      expect(json).to eq('status' => 'ok', 'commit' => 'abcdef1', 'missing_env' => [])
      expect(response.body).not_to include('secret-value')
    end

    [nil, ''].each do |value|
      it "returns 503 when a required variable is #{value.inspect}" do
        ENV['SLACK_SIGNING_SECRET'] = value

        get '/healthz'

        expect(response).to have_http_status(:service_unavailable)
        expect(json).to include('status' => 'error', 'missing_env' => ['SLACK_SIGNING_SECRET'])
      end
    end

    it 'does not depend on DynamoDB or SQS' do
      allow(Dynamoid).to receive(:adapter).and_raise(Seahorse::Client::NetworkingError, StandardError.new('down'))
      allow(HealthCheck).to receive(:queued_jobs).and_raise(Seahorse::Client::NetworkingError, StandardError.new('down'))

      get '/healthz'

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /healthz/details' do
    before { allow(HealthCheck).to receive(:queued_jobs).and_return(2) }

    it 'returns 200 when every dependency works' do
      get '/healthz/details'

      expect(response).to have_http_status(:ok)
      expect(json).to include('dependencies' => { 'database' => true, 'queue' => true }, 'queued_jobs' => 2)
    end

    it 'returns 503 without the error message when DynamoDB is down' do
      allow(Dynamoid.adapter.client).to receive(:describe_table)
        .and_raise(Seahorse::Client::NetworkingError, StandardError.new('https://secret-host'))

      get '/healthz/details'

      expect(response).to have_http_status(:service_unavailable)
      expect(json['dependencies']).to include('database' => false, 'queue' => true)
      expect(response.body).not_to include('secret-host')
    end

    it 'returns 503 without the error message when SQS is down' do
      allow(HealthCheck).to receive(:queued_jobs)
        .and_raise(Seahorse::Client::NetworkingError, StandardError.new('https://secret-queue'))

      get '/healthz/details'

      expect(response).to have_http_status(:service_unavailable)
      expect(json['dependencies']).to include('database' => true, 'queue' => false)
      expect(json['queued_jobs']).to be_nil
      expect(response.body).not_to include('secret-queue')
    end
  end
end
