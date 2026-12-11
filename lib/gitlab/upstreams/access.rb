# frozen_string_literal: true

module Gitlab
  module Upstreams
    module Access
      def self.register?(user, namespace)
        return false unless user && namespace
        return true if user.can_admin_all_resources?

        if namespace.is_a?(Group)
          Ability.allowed?(user, :admin_group, namespace)
        else
          namespace.owner == user
        end
      end

      def self.use?(user, namespace)
        return false unless user && namespace
        return true if register?(user, namespace)

        namespace.is_a?(Group) && namespace.max_member_access_for_user(user) >= Gitlab::Access::MAINTAINER
      end
    end
  end
end
