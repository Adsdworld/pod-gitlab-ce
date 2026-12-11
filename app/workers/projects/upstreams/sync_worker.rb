# frozen_string_literal: true

module Projects
  module Upstreams
    class SyncWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :source_code_management
      urgency :high
      worker_has_external_dependencies!
      idempotent!
      deduplicate :until_executing

      sidekiq_options retry: 2

      def perform(project_id)
        project = Project.find_by_id(project_id)
        return unless project

        SyncService.new(project, Users::Internal.admin_bot).execute
      end
    end
  end
end
