# frozen_string_literal: true

module Namespaces
  module AgentFleets
    class ProvisionWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      idempotent!
      deduplicate :until_executed

      sidekiq_options retry: 5

      sidekiq_retry_in { |count| 10 * (count + 1) }

      sidekiq_retries_exhausted do |job, _exception|
        ::Namespaces::AgentFleet.find_by_id(job['args'].first)&.update!(status: :failed)
      end

      def perform(fleet_id)
        fleet = ::Namespaces::AgentFleet.find_by_id(fleet_id)
        return unless fleet && !fleet.status_ready?

        ::Namespaces::AgentFleets::ProvisionService.new(fleet).execute
      rescue StandardError => e
        fleet&.update!(status: :pending, last_error: e.message.truncate(255))
        raise
      end
    end
  end
end
