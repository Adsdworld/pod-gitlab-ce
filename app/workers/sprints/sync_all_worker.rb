# frozen_string_literal: true

module Sprints
  class SyncAllWorker
    include ApplicationWorker

    data_consistency :always
    idempotent!

    include CronjobQueue

    feature_category :planning_views

    def perform
      return unless ::Gitlab::Sprint.enabled?

      Group.where(parent_id: nil).find_each { |group| SyncWorker.schedule(group) }
      Project.joins(:namespace).where(namespaces: { type: 'User' }).find_each { |project| SyncWorker.schedule(project) }
    end
  end
end
