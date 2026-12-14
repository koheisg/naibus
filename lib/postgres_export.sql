-- Exports the Render PostgreSQL data as one JSON document for
-- lib/postgres_import.rb. Users carry their workspace's Slack team id, which
-- is the key in DynamoDB, instead of the workspace's row id.
SELECT json_build_object(
  'workspaces', (SELECT coalesce(json_agg(w), '[]') FROM workspaces w),
  'chat_threads', (SELECT coalesce(json_agg(c), '[]') FROM chat_threads c),
  'users', (
    SELECT coalesce(json_agg(json_build_object(
      'workspace_code', w.workspace_code, 'slack_user_id', u.slack_user_id,
      'created_at', u.created_at, 'updated_at', u.updated_at
    )), '[]')
    FROM users u JOIN workspaces w ON w.id = u.workspace_id
  ),
  'admin_passkeys', (SELECT coalesce(json_agg(p), '[]') FROM admin_passkeys p)
);
