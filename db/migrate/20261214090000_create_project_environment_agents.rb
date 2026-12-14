# frozen_string_literal: true

class CreateProjectEnvironmentAgents < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  PROJECT_SLUG_INDEX = 'index_project_environment_agents_on_project_id_and_slug'
  ENVIRONMENT_INDEX = 'index_project_environment_agents_on_environment_id'
  AGENT_INDEX = 'index_project_environment_agents_on_cluster_agent_id'

  # Written to be run again: without a transaction, a failure leaves the table behind
  def up
    unless table_exists?(:project_environment_agents)
      create_table :project_environment_agents do |t|
        t.bigint :project_id, null: false
        t.bigint :environment_id
        t.bigint :cluster_agent_id
        t.timestamps_with_timezone null: false
        t.integer :status, limit: 2, null: false, default: 0
        t.text :environment_slug, null: false, limit: 255
        t.text :namespace, null: false, limit: 63
        t.text :last_error, limit: 255
      end
    end

    add_concurrent_index :project_environment_agents, [:project_id, :environment_slug], unique: true,
      name: PROJECT_SLUG_INDEX
    add_concurrent_index :project_environment_agents, :environment_id, name: ENVIRONMENT_INDEX
    add_concurrent_index :project_environment_agents, :cluster_agent_id, name: AGENT_INDEX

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
