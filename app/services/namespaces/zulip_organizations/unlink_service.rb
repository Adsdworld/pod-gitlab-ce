# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class UnlinkService < BaseService
      def execute
        return forbidden unless allowed?

        ::Namespaces::ZulipOrganization.find_by(namespace_id: group.id)&.destroy!
        ServiceResponse.success
      end
    end
  end
end
