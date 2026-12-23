# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Daily: replaces the registry token of every environment whose token expires soon, and checks that
    # every namespace still references its image pull secret.
    class RegistryRenewalWorker
      include ApplicationWorker

      data_consistency :always
      idempotent!

      include CronjobQueue

      feature_category :groups_and_projects

      def perform
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        return unless platform

        user = ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
        ::Projects::EnvironmentAgent.status_ready.find_each do |record|
          next unless ::Projects::EnvironmentAgents::RegistryTokenService.due?(record)

          ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
            ::Projects::EnvironmentAgents::RegistryTokenService.new(record, user: user).renew
          end
        rescue StandardError => e
          # one environment must not stop the others: it is tried again tomorrow
          Gitlab::ErrorTracking.track_exception(e, project_id: record.project_id)
        end

        check_references(platform, user)
      end

      private

      def check_references(platform, user)
        return unless ::Projects::EnvironmentAgent.status_ready.exists?

        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          ::Projects::EnvironmentAgents::RegistryTokenService.check_references(platform, user: user)
        end
      rescue StandardError => e
        Gitlab::ErrorTracking.track_exception(e, project_id: platform.id)
      end
    end
  end
end
