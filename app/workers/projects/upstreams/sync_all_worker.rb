# frozen_string_literal: true

module Projects
  module Upstreams
    class SyncAllWorker
      include ApplicationWorker

      data_consistency :always
      idempotent!

      # rubocop:disable Scalability/CronWorkerContext
      include CronjobQueue
      # rubocop:enable Scalability/CronWorkerContext

      feature_category :source_code_management

      def perform
        ProjectUpstream.enabled.distinct.pluck(:project_id).each { |id| SyncWorker.perform_async(id) }
      end
    end
  end
end
