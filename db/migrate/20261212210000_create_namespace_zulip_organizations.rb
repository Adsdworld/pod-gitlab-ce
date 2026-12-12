# frozen_string_literal: true

class CreateNamespaceZulipOrganizations < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  def up
    create_table :namespace_zulip_organizations do |t|
      t.bigint :namespace_id, null: false
      t.bigint :created_by_id
      t.timestamps_with_timezone null: false
      t.integer :source, limit: 2, null: false, default: 0
      t.integer :status, limit: 2, null: false, default: 0
      t.text :url, null: false, limit: 255
      t.text :last_error, limit: 255

      t.index :namespace_id, unique: true
      t.index :url, unique: true
      t.index :created_by_id
    end

    add_concurrent_foreign_key :namespace_zulip_organizations, :namespaces, column: :namespace_id, on_delete: :cascade
    add_concurrent_foreign_key :namespace_zulip_organizations, :users, column: :created_by_id, on_delete: :nullify
  end

  def down
    drop_table :namespace_zulip_organizations
  end
end
