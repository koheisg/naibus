# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Health', type: :request do
  let(:env) { HealthCheck::REQUIRED_ENV.index_with { 'secret-value' }.merge('RENDER_GIT_COMMIT' => 'abcdef1234567') }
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

    it 'does not depend on Redis' do
      allow(Sidekiq).to receive(:redis).and_raise(RedisClient::CannotConnectError)

      get '/healthz'

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /healthz/details' do
    let(:processes) { 2 }

    before do
      allow(Sidekiq).to receive(:redis).and_return('PONG')
      allow(Sidekiq::ProcessSet).to receive(:new).and_return(instance_double(Sidekiq::ProcessSet, size: processes))
    end

    it 'returns 200 when every dependency works' do
      get '/healthz/details'

      expect(response).to have_http_status(:ok)
      expect(json).to include('dependencies' => { 'database' => true, 'redis' => true, 'worker' => true },
                              'worker_processes' => 2)
    end

    context 'when no worker is running' do
      let(:processes) { 0 }

      it 'returns 503' do
        get '/healthz/details'

        expect(response).to have_http_status(:service_unavailable)
        expect(json['dependencies']).to include('redis' => true, 'worker' => false)
      end
    end

    it 'returns 503 without the error message when Redis is down' do
      allow(Sidekiq).to receive(:redis).and_raise(RedisClient::CannotConnectError, 'redis://secret-host')

      get '/healthz/details'

      expect(response).to have_http_status(:service_unavailable)
      expect(json['dependencies']).to include('redis' => false)
      expect(response.body).not_to include('secret-host')
    end
  end
end
