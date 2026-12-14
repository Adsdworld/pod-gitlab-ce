# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    class TeardownWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      idempotent!
      deduplicate :until_executed

      sidekiq_options retry: 5

      sidekiq_retry_in { |count| 10 * (count + 1) }

      def perform(project_id, agent_name, mode)
        ::Projects::EnvironmentAgents::TeardownService.new(project_id: project_id, agent_name: agent_name,
          mode: mode).execute
      end
    end
  end
end
