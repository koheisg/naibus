# frozen_string_literal: true

class CreateAdminPasskeys < ActiveRecord::Migration[7.2]
  def change
    create_table :admin_passkeys do |t|
      t.string :credential_id, null: false
      t.text :public_key, null: false
      t.bigint :sign_count, null: false, default: 0
      t.string :nickname
      t.datetime :last_used_at

      t.timestamps
    end
    add_index :admin_passkeys, :credential_id, unique: true
  end
end
