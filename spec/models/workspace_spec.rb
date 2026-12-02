# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Workspace, type: :model do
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

    it 'saves the team name returned by team.info' do
      allow(slack_client).to receive(:team_info)
        .and_return({ 'team' => { 'name' => 'Fetched Team' } })

      expect(workspace.fetch_name_from_slack).to eq('Fetched Team')
      expect(workspace.reload.name).to eq('Fetched Team')
    end

    it 'returns nil without raising when the API call fails' do
      allow(slack_client).to receive(:team_info).and_raise(StandardError, 'slack api error')

      expect(workspace.fetch_name_from_slack).to be_nil
      expect(workspace.reload.name).to be_nil
    end
  end
end
