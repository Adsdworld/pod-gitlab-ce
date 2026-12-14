# frozen_string_literal: true

module Namespaces
  module CiRunners
    # A deleted top-level group takes its runner with it: the namespace and the manager in k3s go too.
    class GroupDeletedWorker
      include ApplicationWorker
      include Gitlab::EventStore::Subscriber

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      idempotent!

      sidekiq_options retry: 5

      def handle_event(event)
        return if event.data[:parent_namespace_id] # a subgroup shares the runner of its top-level group
        return unless ::Gitlab::GroupRunner.enabled?

        ::Namespaces::CiRunners::TeardownService.new(group_id: event.data[:group_id]).execute
      end
    end
  end
end
