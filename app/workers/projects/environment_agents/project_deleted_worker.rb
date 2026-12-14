# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Removes every agent of a deleted project from the platform. The project's own rows are
    # already gone by then, so agents are found by name.
    class ProjectDeletedWorker
      include ApplicationWorker
      include Gitlab::EventStore::Subscriber

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      idempotent!

      sidekiq_options retry: 5

      def handle_event(event)
        ::Projects::EnvironmentAgents::TeardownService.delete_all_for_project(event.data[:project_id])
      end
    end
  end
end
