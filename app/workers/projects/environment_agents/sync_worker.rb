# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Daily: brings the agents which already run up to date (their configuration, the link of their environment),
    # so that a change of what the platform writes reaches the environments which exist already.
    class SyncWorker
      include ApplicationWorker

      data_consistency :always
      idempotent!

      include CronjobQueue

      feature_category :groups_and_projects

      def perform
        return unless ::Gitlab::EnvironmentAgent::Cluster.platform_project

        ::Projects::EnvironmentAgent.status_ready.find_each do |record|
          ::Projects::EnvironmentAgents::ProvisionService.new(record).sync
        rescue StandardError => e
          # one environment must not stop the others: it is tried again tomorrow
          Gitlab::ErrorTracking.track_exception(e, project_id: record.project_id)
        end
      end
    end
  end
end
