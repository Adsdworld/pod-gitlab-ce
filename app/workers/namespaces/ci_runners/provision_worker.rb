# frozen_string_literal: true

module Namespaces
  module CiRunners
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
        ::Namespaces::CiRunner.find_by_id(job['args'].first)&.update!(status: :failed)
      end

      def perform(ci_runner_id)
        record = ::Namespaces::CiRunner.find_by_id(ci_runner_id)
        return unless record && !record.status_ready?

        result = ::Namespaces::CiRunners::ProvisionService.new(record).execute
        self.class.perform_in(::Gitlab::GroupRunner::POLL_INTERVAL, record.id) if result.state == :waiting
      rescue StandardError => e
        record&.update!(last_error: e.message.truncate(255))
        raise
      end
    end
  end
end
