# frozen_string_literal: true

module Namespaces
  module AgentFleets
    class CreateService
      def self.allowed?(group, user)
        return false unless user

        Ability.allowed?(user, :admin_group, group) ||
          (group.max_member_access_for_user(user) >= ::Gitlab::Access::MAINTAINER &&
            Ability.allowed?(user, :create_projects, group))
      end

      def initialize(group:, current_user:, params: {})
        @group = group
        @current_user = current_user
        @params = params
      end

      def execute
        return forbidden unless maintainer?(group)

        provider = params[:provider].presence || 'anthropic'
        return invalid(s_('GroupAgentFleet|This provider is not supported yet')) unless provider == 'anthropic'

        target = target_group
        return target if target.is_a?(ServiceResponse)

        create_fleet(target, provider)
      end

      private

      attr_reader :group, :current_user, :params

      def create_fleet(target, provider)
        fleet = ::Namespaces::AgentFleet.find_or_initialize_by(namespace_id: target.id)
        return invalid(s_('GroupAgentFleet|This group already has an agents fleet')) if fleet.status_ready?

        if fleet.new_record?
          taken = taken_paths(target)
          if taken.any?
            return invalid(format(s_('GroupAgentFleet|These names are already taken: %{names}'),
              names: taken.join(', ')))
          end
        end

        fleet.assign_attributes(namespace: target, provider: provider, status: :pending, last_error: nil,
          created_by: current_user)
        token = params[:token].to_s.strip.presence
        fleet.token = token if token
        return invalid(fleet.errors.full_messages.to_sentence) unless fleet.save

        ::Namespaces::AgentFleets::ProvisionWorker.perform_async(fleet.id)
        ServiceResponse.success(payload: { fleet: fleet })
      end

      def target_group
        path = params[:subgroup].to_s.strip
        return group if path.empty?

        existing = group.children.find { |child| child.path.casecmp?(path) }
        return maintainer?(existing) ? existing : forbidden if existing
        return forbidden unless Ability.allowed?(current_user, :create_subgroup, group)

        result = ::Groups::CreateService.new(current_user, path: path, name: path, parent_id: group.id,
          visibility_level: group.visibility_level, organization_id: group.organization_id).execute
        return invalid(result.payload[:group].errors.full_messages.to_sentence) if result.error?

        result.payload[:group]
      end

      def taken_paths(target)
        paths = ::Namespaces::AgentFleet::PROJECTS.values
        taken = paths.select { |path| ::Project.find_by_full_path("#{target.full_path}/#{path}") }
        taken + target.children.map(&:path).select { |path| paths.include?(path.downcase) }
      end

      def maintainer?(target)
        self.class.allowed?(target, current_user)
      end

      def forbidden
        ServiceResponse.error(message: s_('GroupAgentFleet|You cannot create an agents fleet in this group'),
          reason: :forbidden)
      end

      def invalid(message)
        ServiceResponse.error(message: message, reason: :invalid)
      end
    end
  end
end
