# frozen_string_literal: true

module Sprints
  class SyncWorker
    include ApplicationWorker

    data_consistency :always
    feature_category :planning_views
    urgency :low
    idempotent!
    deduplicate :until_executed

    PARENT_CLASSES = %w[Group Project].freeze

    def self.needed?
      ::Gitlab::Sprint.enabled? || ::Labels::AddDefaultLabelsService.titles.any?
    end

    def self.schedule(parent)
      return unless needed?

      eligible = parent.is_a?(Group) ? parent.root? : parent.personal?
      perform_async(parent.is_a?(Group) ? 'Group' : 'Project', parent.id) if eligible
    end

    def perform(parent_class, parent_id)
      return unless PARENT_CLASSES.include?(parent_class)

      parent = parent_class.constantize.find_by_id(parent_id)
      return unless parent

      ::Labels::AddDefaultLabelsService.new(parent).execute
      SyncService.new(parent).execute
    end
  end
end
