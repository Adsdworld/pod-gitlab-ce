# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class ProvisionWorker
      include ApplicationWorker

      data_consistency :always
      feature_category :groups_and_projects
      urgency :low
      worker_has_external_dependencies!
      idempotent!
      deduplicate :until_executing

      sidekiq_options retry: 2

      def perform(organization_id)
        organization = ::Namespaces::ZulipOrganization.find_by_id(organization_id)
        return unless organization&.source_created? && !organization.status_ready?

        group = organization.namespace
        ::Gitlab::Zulip::Hosts.add(::Gitlab::Zulip::Config.subdomain(group))
        ::Gitlab::Zulip::Client.new.create_organization(subdomain: ::Gitlab::Zulip::Config.subdomain(group),
          name: group.name, owner: organization.created_by || group.owners.first)
        organization.update!(status: :ready, last_error: nil)
      rescue ::Gitlab::Zulip::Client::Error, SystemCallError => e
        organization.update!(status: :failed, last_error: e.message.truncate(255))
      end
    end
  end
end
