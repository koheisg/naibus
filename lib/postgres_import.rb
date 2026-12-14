# frozen_string_literal: true

# Copies the data exported from the Render PostgreSQL database into DynamoDB,
# once, when naibus moves to Lambda. Writing an item again overwrites it, so
# running the import twice gives the same result; run it once more just
# before switching the DNS to pick up what changed in the meantime.
#
# Export the data with (the URL is the database's External Database URL):
#
#   psql "$DATABASE_URL" -At -f lib/postgres_export.sql > export.json
#
# The file holds Slack and OpenAI tokens: delete it after the import.
class PostgresImport
  TIMES = %w[created_at updated_at last_used_at].freeze

  attr_reader :skipped

  def initialize(export)
    @export = export
    @skipped = Hash.new(0)
  end

  # Returns the number of items written to each table.
  def call
    {
      workspaces: write(Workspace, @export.fetch('workspaces').map { workspace(_1) }),
      chat_threads: write(ChatThread, chat_threads),
      users: write(User, @export.fetch('users').filter_map { user(_1) }),
      admin_passkeys: write(AdminPasskey, @export.fetch('admin_passkeys').map { admin_passkey(_1) })
    }
  end

  private

  def write(model, items)
    items.map { utc_times(_1) }.each_slice(25) { |slice| model.import(slice) }
    items.size
  end

  # Rails stored the times in UTC, and PostgreSQL exports them without a zone.
  def utc_times(item)
    item.to_h { |key, value| [key, TIMES.include?(key) && value ? Time.find_zone('UTC').parse(value) : value] }
  end

  def workspace(row)
    row.slice('workspace_code', 'access_token', 'open_ai_access_token', 'system_message', 'name',
              'created_at', 'updated_at')
       .merge('open_ai_model' => Workspace::OPEN_AI_MODELS.fetch(row['open_ai_model'] || 0))
  end

  # message_code is Slack's client_msg_id, which some messages lack. Those are
  # keyed by their ts, as the Slack controller now does, and by their id when
  # two of them share a ts.
  def chat_threads
    taken = Set.new
    @export.fetch('chat_threads').sort_by { _1['id'] }.filter_map do |row|
      role = ChatThread::ROLES[row['role']] if row['role']
      next skip(:chat_threads_without_role) unless role

      code = row['message_code'].presence || "ts-#{row['ts_code']}"
      code = "#{code}-#{row['id']}" if taken.include?([code, role])
      taken << [code, role]
      row.slice('ts_code', 'message', 'team_code', 'channel_code', 'created_at', 'updated_at')
         .merge('message_code' => code, 'role' => role)
    end
  end

  def user(row)
    return skip(:users_without_slack_id) if row['slack_user_id'].blank?

    row.slice('workspace_code', 'slack_user_id', 'created_at', 'updated_at')
  end

  def admin_passkey(row)
    row.slice('credential_id', 'public_key', 'sign_count', 'nickname', 'last_used_at', 'created_at', 'updated_at')
  end

  def skip(reason)
    @skipped[reason] += 1
    nil
  end
end
