# frozen_string_literal: true

module Namespaces
  module ZulipOrganizations
    class BaseService
      def initialize(group:, current_user:, params: {})
        @group = group
        @current_user = current_user
        @params = params
      end

      private

      attr_reader :group, :current_user, :params

      def allowed?
        Ability.allowed?(current_user, :admin_group, group)
      end

      def forbidden
        ServiceResponse.error(message: s_('GroupZulip|You cannot change the Zulip organization of this group'),
          reason: :forbidden)
      end
    end
  end
end
