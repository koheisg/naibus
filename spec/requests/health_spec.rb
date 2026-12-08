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

    it 'does not depend on the database' do
      allow(ActiveRecord::Base).to receive(:connection).and_raise(ActiveRecord::ConnectionNotEstablished)

      get '/healthz'

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /healthz/details' do
    def register_worker(heartbeat_at)
      SolidQueue::Process.create!(kind: 'Worker', name: "worker-#{SecureRandom.hex(4)}", pid: 1,
                                  hostname: 'test', last_heartbeat_at: heartbeat_at)
    end

    before { 2.times { register_worker(Time.current) } }

    it 'returns 200 when every dependency works' do
      get '/healthz/details'

      expect(response).to have_http_status(:ok)
      expect(json).to include('dependencies' => { 'database' => true, 'worker' => true },
                              'worker_processes' => 2)
    end

    context 'when no worker has a recent heartbeat' do
      before do
        SolidQueue::Process.delete_all
        register_worker(1.hour.ago)
      end

      it 'returns 503' do
        get '/healthz/details'

        expect(response).to have_http_status(:service_unavailable)
        expect(json['dependencies']).to include('database' => true, 'worker' => false)
        expect(json['worker_processes']).to eq(0)
      end
    end

    it 'returns 503 without the error message when the database is down' do
      allow(ActiveRecord::Base).to receive(:connection)
        .and_raise(ActiveRecord::ConnectionNotEstablished, 'postgres://secret-host')
      allow(HealthCheck).to receive(:worker_processes)
        .and_raise(ActiveRecord::ConnectionNotEstablished, 'postgres://secret-host')

      get '/healthz/details'

      expect(response).to have_http_status(:service_unavailable)
      expect(json['dependencies']).to include('database' => false, 'worker' => false)
      expect(response.body).not_to include('secret-host')
    end
  end
end
