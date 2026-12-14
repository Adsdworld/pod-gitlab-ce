# frozen_string_literal: true

class CreateNamespaceCiRunners < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  # The runner is in another database (ci_runners): its id is kept without a foreign key
  def up
    create_table :namespace_ci_runners do |t|
      t.bigint :namespace_id, null: false
      t.bigint :runner_id
      t.timestamps_with_timezone null: false
      t.integer :status, limit: 2, null: false, default: 0
      t.text :kube_namespace, null: false, limit: 63
      t.text :last_error, limit: 255

      t.index :namespace_id, unique: true
    end

    add_concurrent_foreign_key :namespace_ci_runners, :namespaces, column: :namespace_id, on_delete: :cascade
  end

  def down
    drop_table :namespace_ci_runners
  end
end
