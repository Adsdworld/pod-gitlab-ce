# frozen_string_literal: true

module Namespaces
  # State of the runner of a top-level group. The runner lives in another database: only its id is kept here.
  class CiRunner < ApplicationRecord
    self.table_name = 'namespace_ci_runners'

    belongs_to :namespace, class_name: 'Group', inverse_of: :ci_runner

    # pending: to be made, provisioning: the platform pipeline is running and the manager has not called GitLab yet,
    # ready: the manager called GitLab, failed: retries exhausted
    enum :status, { pending: 0, provisioning: 1, ready: 2, failed: 3 }, prefix: true

    validates :namespace_id, uniqueness: true
    validates :kube_namespace, presence: true, length: { maximum: 63 }

    # The row of the group, as pending when it does not exist yet
    def self.for_group!(group)
      find_or_create_by!(namespace_id: group.id) do |record|
        record.kube_namespace = ::Gitlab::GroupRunner.namespace(group.id)
      end
    end

    def runner
      ::Ci::Runner.find_by_id(runner_id) if runner_id
    end
  end
end
