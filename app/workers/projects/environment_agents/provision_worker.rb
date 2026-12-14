# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    class ProvisionWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      idempotent!
      deduplicate :until_executing

      sidekiq_options retry: 5

      sidekiq_retry_in { |count| 10 * (count + 1) }

      sidekiq_retries_exhausted do |job, _exception|
        ::Projects::EnvironmentAgent.find_by_id(job['args'].first)&.update!(status: :failed)
      end

      def perform(environment_agent_id)
        record = ::Projects::EnvironmentAgent.find_by_id(environment_agent_id)
        return unless record && !record.status_ready? && !record.status_deleting?

        result = ::Projects::EnvironmentAgents::ProvisionService.new(record).execute
        self.class.perform_in(::Gitlab::EnvironmentAgent::Cluster::POLL_INTERVAL, record.id) if result.state == :waiting
      rescue StandardError => e
        record&.update!(last_error: e.message.truncate(255))
        raise
      end
    end
  end
end
