# frozen_string_literal: true

class CreateProjectEnvironmentAgents < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  def up
    create_table :project_environment_agents do |t|
      t.bigint :project_id, null: false
      t.bigint :environment_id
      t.bigint :cluster_agent_id
      t.timestamps_with_timezone null: false
      t.integer :status, limit: 2, null: false, default: 0
      t.text :environment_slug, null: false, limit: 255
      t.text :namespace, null: false, limit: 63
      t.text :last_error, limit: 255

      t.index [:project_id, :environment_slug], unique: true
      t.index :environment_id
      t.index :cluster_agent_id
    end

    add_concurrent_foreign_key :project_environment_agents, :projects, column: :project_id, on_delete: :cascade
    add_concurrent_foreign_key :project_environment_agents, :environments, column: :environment_id,
      on_delete: :nullify
    add_concurrent_foreign_key :project_environment_agents, :cluster_agents, column: :cluster_agent_id,
      on_delete: :nullify
  end

  def down
    drop_table :project_environment_agents
  end
end
