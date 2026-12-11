# frozen_string_literal: true

class AddOwnerToGithubSyncApps < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  def up
    add_column :github_sync_apps, :namespace_id, :bigint
    add_column :github_sync_apps, :created_by_id, :bigint

    add_concurrent_index :github_sync_apps, :namespace_id, unique: true, name: 'index_github_sync_apps_on_namespace_id'
    add_concurrent_index :github_sync_apps, :app_id, unique: true, name: 'index_github_sync_apps_on_app_id'

    add_concurrent_foreign_key :github_sync_apps, :namespaces, column: :namespace_id, on_delete: :cascade
    add_concurrent_foreign_key :github_sync_apps, :users, column: :created_by_id, on_delete: :nullify
  end

  def down
    remove_column :github_sync_apps, :created_by_id
    remove_column :github_sync_apps, :namespace_id
    remove_concurrent_index_by_name :github_sync_apps, 'index_github_sync_apps_on_app_id'
  end
end
