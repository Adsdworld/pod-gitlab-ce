# frozen_string_literal: true

class AddDomainToNamespaceSettings < Gitlab::Database::Migration[2.4]
  milestone '19.6'

  disable_ddl_transaction!

  # down drops the column, and its length constraint with it
  def up
    with_lock_retries do
      add_column :namespace_settings, :domain, :text, if_not_exists: true
    end

    add_text_limit :namespace_settings, :domain, 253
  end

  def down
    with_lock_retries do
      remove_column :namespace_settings, :domain, if_exists: true
    end
  end
end
