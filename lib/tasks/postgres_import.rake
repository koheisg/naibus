# frozen_string_literal: true

desc 'Copy the PostgreSQL export (lib/postgres_export.sql) into DynamoDB: bin/rails postgres_import < export.json'
task postgres_import: :environment do
  require Rails.root.join('lib/postgres_import')

  models = [Workspace, ChatThread, User, AdminPasskey]
  # Terraform makes the production tables.
  models.each { |model| model.create_table(sync: true) } unless Rails.env.production?

  import = PostgresImport.new(JSON.parse($stdin.read))
  written = import.call
  written.each do |table, count|
    model = { workspaces: Workspace, chat_threads: ChatThread, users: User, admin_passkeys: AdminPasskey }[table]
    puts "#{table}: wrote #{count}, table now has #{model.count}"
  end
  import.skipped.each { |reason, count| puts "skipped #{count} #{reason}" }
end
