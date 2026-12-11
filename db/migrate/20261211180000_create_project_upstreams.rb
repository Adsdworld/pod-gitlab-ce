# frozen_string_literal: true

class CreateProjectUpstreams < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  def up
    create_table :project_upstreams do |t|
      t.bigint :project_id, null: false
      t.timestamps_with_timezone null: false
      t.datetime_with_timezone :last_synced_at
      t.boolean :enabled, null: false, default: true
      t.text :repository, null: false, limit: 255
      t.text :last_error, limit: 1024

      t.index [:project_id, :repository], unique: true
    end

    create_table :project_upstream_refs do |t|
      t.bigint :project_upstream_id, null: false
      t.bigint :project_id, null: false
      t.timestamps_with_timezone null: false
      t.text :ref, null: false, limit: 1024
      t.text :sha, limit: 64
      t.text :hub_sha, limit: 64

      t.index [:project_upstream_id, :ref], unique: true
      t.index :project_id
    end

    create_table :github_sync_apps do |t|
      t.bigint :app_id, null: false
      t.timestamps_with_timezone null: false
      t.jsonb :private_key, null: false
      t.jsonb :webhook_secret, null: false
    end

    add_concurrent_foreign_key :project_upstreams, :projects, column: :project_id, on_delete: :cascade
    add_concurrent_foreign_key :project_upstream_refs, :projects, column: :project_id, on_delete: :cascade
    add_concurrent_foreign_key :project_upstream_refs, :project_upstreams, column: :project_upstream_id,
      on_delete: :cascade
  end

  def down
    drop_table :project_upstream_refs
    drop_table :project_upstreams
    drop_table :github_sync_apps
  end

  disable_ddl_transaction!
end
