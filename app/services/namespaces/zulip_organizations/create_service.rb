# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class CreateService < BaseService
      def execute
        return forbidden unless allowed?
        return unavailable unless ::Gitlab::Zulip::Config.creatable?(group)

        organization = ::Namespaces::ZulipOrganization.find_or_initialize_by(namespace_id: group.id)
        return already_linked if organization.persisted? && organization.status_ready?

        organization.assign_attributes(namespace: group, url: ::Gitlab::Zulip::Config.url_for(group),
          source: :created, status: :pending, last_error: nil, created_by: current_user)

        unless organization.save
          return ServiceResponse.error(message: organization.errors.full_messages.to_sentence, reason: :invalid)
        end

        ::Namespaces::ZulipOrganizations::ProvisionWorker.perform_async(organization.id)
        ServiceResponse.success(payload: { organization: organization })
      end

      private

      def unavailable
        ServiceResponse.error(message: s_('GroupZulip|No Zulip organization can be created for this group'),
          reason: :invalid)
      end

      def already_linked
        ServiceResponse.error(message: s_('GroupZulip|This group already has a Zulip organization'),
          reason: :invalid)
      end
    end
  end
end
