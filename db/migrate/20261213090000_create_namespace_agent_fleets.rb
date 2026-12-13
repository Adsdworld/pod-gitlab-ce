# frozen_string_literal: true

class CreateNamespaceAgentFleets < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  def up
    create_table :namespace_agent_fleets do |t|
      t.bigint :namespace_id, null: false
      t.bigint :created_by_id
      t.bigint :agents_project_id
      t.bigint :data_project_id
      t.bigint :fleet_project_id
      t.timestamps_with_timezone null: false
      t.integer :provider, limit: 2, null: false, default: 0
      t.integer :status, limit: 2, null: false, default: 1
      t.text :last_error, limit: 255
      t.jsonb :token

      t.index :namespace_id, unique: true
      t.index :created_by_id
      t.index :agents_project_id
      t.index :data_project_id
      t.index :fleet_project_id
    end

    add_concurrent_foreign_key :namespace_agent_fleets, :namespaces, column: :namespace_id, on_delete: :cascade
    add_concurrent_foreign_key :namespace_agent_fleets, :users, column: :created_by_id, on_delete: :nullify
    add_concurrent_foreign_key :namespace_agent_fleets, :projects, column: :agents_project_id, on_delete: :nullify
    add_concurrent_foreign_key :namespace_agent_fleets, :projects, column: :data_project_id, on_delete: :nullify
    add_concurrent_foreign_key :namespace_agent_fleets, :projects, column: :fleet_project_id, on_delete: :nullify
  end

  def down
    drop_table :namespace_agent_fleets
  end
end
