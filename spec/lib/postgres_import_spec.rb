# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/postgres_import')

RSpec.describe PostgresImport do
  # As PostgreSQL exports a Rails timestamp: UTC, without a zone.
  let(:time) { '2026-12-01T01:00:00.123456' }
  let(:export) do
    {
      'workspaces' => [
        { 'id' => 1, 'workspace_code' => 'T1', 'access_token' => 'xoxb-1', 'open_ai_access_token' => 'sk-1',
          'system_message' => nil, 'open_ai_model' => 1, 'name' => 'Team', 'created_at' => time, 'updated_at' => time }
      ],
      'chat_threads' => [
        { 'id' => 1, 'message_code' => 'msg-1', 'role' => 0, 'ts_code' => '1.1', 'message' => 'hi',
          'team_code' => 'T1', 'channel_code' => 'C1', 'created_at' => time, 'updated_at' => time },
        { 'id' => 2, 'message_code' => 'msg-1', 'role' => 1, 'ts_code' => '1.1', 'message' => 'hello',
          'team_code' => 'T1', 'channel_code' => 'C1', 'created_at' => time, 'updated_at' => time },
        { 'id' => 3, 'message_code' => nil, 'role' => 0, 'ts_code' => '2.2', 'message' => 'a',
          'team_code' => 'T1', 'channel_code' => 'C1', 'created_at' => time, 'updated_at' => time },
        { 'id' => 4, 'message_code' => nil, 'role' => 0, 'ts_code' => '2.2', 'message' => 'b',
          'team_code' => 'T1', 'channel_code' => 'C1', 'created_at' => time, 'updated_at' => time },
        { 'id' => 5, 'message_code' => 'msg-5', 'role' => nil, 'ts_code' => '3.3', 'message' => 'c',
          'team_code' => 'T1', 'channel_code' => 'C1', 'created_at' => time, 'updated_at' => time }
      ],
      'users' => [
        { 'workspace_code' => 'T1', 'slack_user_id' => 'U1', 'created_at' => time, 'updated_at' => time },
        { 'workspace_code' => 'T1', 'slack_user_id' => nil, 'created_at' => time, 'updated_at' => time }
      ],
      'admin_passkeys' => [
        { 'id' => 1, 'credential_id' => 'cred-1', 'public_key' => 'pk', 'sign_count' => 3, 'nickname' => 'Mac',
          'last_used_at' => nil, 'created_at' => time, 'updated_at' => time }
      ]
    }
  end

  it 'copies every table and names the OpenAI model stored as an index' do
    import = described_class.new(export)

    expect(import.call).to eq(workspaces: 1, chat_threads: 4, users: 1, admin_passkeys: 1)
    expect(Workspace.find('T1')).to have_attributes(open_ai_model: 'gpt-6.1-terra', access_token: 'xoxb-1')
    expect(ChatThread.find('assistant:msg-1')).to have_attributes(message: 'hello')
    expect(ChatThread.find('assistant:msg-1').created_at.to_time).to be_within(1.second).of(Time.utc(2026, 12, 1, 1))
    expect(AdminPasskey.find('cred-1')).to have_attributes(sign_count: 3)
    expect(User.count).to eq(1)
    expect(import.skipped).to eq(chat_threads_without_role: 1, users_without_slack_id: 1)
  end

  it 'keys messages without a client_msg_id by their ts, and by their id when the ts repeats' do
    described_class.new(export).call

    expect(ChatThread.find('user:ts-2.2').message).to eq('a')
    expect(ChatThread.find('user:ts-2.2-4').message).to eq('b')
  end

  it 'gives the same result when run again' do
    2.times { described_class.new(export).call }

    expect(ChatThread.count).to eq(4)
  end
end
