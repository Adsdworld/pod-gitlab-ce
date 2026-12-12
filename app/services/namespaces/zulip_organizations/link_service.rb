# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class LinkService < BaseService
      def execute
        return forbidden unless allowed?

        organization = ::Namespaces::ZulipOrganization.find_or_initialize_by(namespace_id: group.id)
        organization.assign_attributes(namespace: group, url: params[:url], source: :linked, status: :ready,
          last_error: nil, created_by: current_user)

        return ServiceResponse.success(payload: { organization: organization }) if organization.save

        ServiceResponse.error(message: organization.errors.full_messages.to_sentence, reason: :invalid,
          payload: { organization: organization })
      end
    end
  end
end
