# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class AccessFinder
      def initialize(user)
        @user = user
      end

      def execute
        organizations.filter_map do |organization|
          level = organization.namespace.max_member_access_for_user(user, only_concrete_membership: true)
          next unless level >= Gitlab::Access::GUEST

          { url: organization.url, role: level >= Gitlab::Access::OWNER ? 'owner' : 'member' }
        end
      end

      private

      attr_reader :user

      def organizations
        ids = user.membership_groups
          .allow_cross_joins_across_databases(url: 'https://gitlab.com/gitlab-org/gitlab/-/issues/420046')
          .map(&:id)

        ::Namespaces::ZulipOrganization.status_ready.source_created.where(namespace_id: ids)
          .includes(:namespace)
      end
    end
  end
end
