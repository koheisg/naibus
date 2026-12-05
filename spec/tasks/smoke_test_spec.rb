# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'smoke_test:run' do
  let(:task) { Rake::Task['smoke_test:run'] }
  before { create(:workspace, access_token: 'xoxb-ok', open_ai_access_token: 'sk-1') }

  before(:context) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  before do
    task.reenable
    create(:workspace, open_ai_access_token: nil)
    allow(HealthCheck).to receive(:commit).and_return('abcdef1')
    allow(OpenAiService).to receive(:call).and_return('OK')
    allow(Slack::Web::Client).to receive(:new) do |token:, **|
      client = instance_double(Slack::Web::Client)
      if token == 'xoxb-ok'
        allow(client).to receive(:auth_test).and_return({ 'ok' => true })
      else
        allow(client).to receive(:auth_test).and_raise(Slack::Web::Api::Errors::InvalidAuth, 'invalid_auth')
      end
      client
    end
  end

  it 'checks each workspace with an OpenAI key right away' do
    expect { task.invoke }.to output("Smoke test: 1 passed, 0 failed (commit abcdef1)\n").to_stdout
    expect(OpenAiService).to have_received(:call).once
  end

  it 'exits with an error when a workspace fails' do
    create(:workspace, access_token: 'xoxb-revoked', open_ai_access_token: 'sk-2')

    expect { task.invoke }
      .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
      .and output("Smoke test: 1 passed, 1 failed (commit abcdef1)\n").to_stdout
  end
end
