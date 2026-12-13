# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Workspace, type: :model do
  describe '.open_ai_models' do
    # Rows saved with the retired gpt-5-nano (0) and gpt-5-mini (1) must read
    # as their successors, so the stored indexes must not change.
    it 'keeps the stored indexes of the retired models' do
      expect(described_class.open_ai_models).to eq('gpt-6-luna' => 0, 'gpt-6.1-terra' => 1)
    end

    it 'reads a row saved with the old gpt-5-mini index as gpt-6.1-terra' do
      workspace = create(:workspace)
      workspace.update_column(:open_ai_model, 1)
      expect(workspace.reload.open_ai_model).to eq('gpt-6.1-terra')
    end
  end

  describe '#display_name' do
    it 'returns the name when present' do
      workspace = build(:workspace, name: 'Example Team', workspace_code: 'T0123')
      expect(workspace.display_name).to eq('Example Team')
    end

    it 'falls back to the workspace_code when the name is blank' do
      workspace = build(:workspace, name: nil, workspace_code: 'T0123')
      expect(workspace.display_name).to eq('T0123')
    end
  end

  describe '#fetch_name_from_slack' do
    let(:workspace) { create(:workspace, name: nil) }
    let(:slack_client) { instance_double(Slack::Web::Client) }

    before { allow(Slack::Web::Client).to receive(:new).and_return(slack_client) }

    it 'saves the team name returned by auth.test' do
      allow(slack_client).to receive(:auth_test)
        .and_return({ 'team' => 'Fetched Team' })

      expect(workspace.fetch_name_from_slack).to eq('Fetched Team')
      expect(workspace.reload.name).to eq('Fetched Team')
    end

    it 'returns nil without raising when the API call fails' do
      allow(slack_client).to receive(:auth_test).and_raise(StandardError, 'slack api error')

      expect(workspace.fetch_name_from_slack).to be_nil
      expect(workspace.reload.name).to be_nil
    end
  end
end
