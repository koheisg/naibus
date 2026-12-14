# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Workspace, type: :model do
  describe '#open_ai_model' do
    it 'defaults to gpt-6-luna' do
      expect(create(:workspace).reload.open_ai_model).to eq('gpt-6-luna')
    end

    it 'rejects a model OpenAI no longer serves' do
      expect(build(:workspace, open_ai_model: 'gpt-5-nano')).to be_invalid
    end
  end

  it 'keeps one workspace per Slack team' do
    workspace = create(:workspace)

    expect { create(:workspace, workspace_code: workspace.workspace_code) }
      .to raise_error(Dynamoid::Errors::RecordNotUnique)
  end

  it 'is found again from an ActiveJob argument' do
    workspace = create(:workspace)

    expect(GlobalID::Locator.locate(workspace.to_global_id)).to have_attributes(workspace_code: workspace.workspace_code)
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
