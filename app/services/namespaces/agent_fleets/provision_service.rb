# frozen_string_literal: true

module Namespaces
  module AgentFleets
    class ProvisionService
      Error = Class.new(StandardError)

      KEY_VARIABLE = 'SOPS_AGE_KEY'
      PROTECTED_PROJECTS = %i[agents_project fleet_project].freeze

      def initialize(fleet)
        @fleet = fleet
        @user = fleet.created_by
      end

      def execute
        raise Error, 'The user who asked for the fleet is gone' unless user&.active?

        create_projects
        PROTECTED_PROJECTS.each { |name| protect(fleet.public_send(name)) }
        content = ::Gitlab::AgentFleet::Content.new(fleet: fleet, public_key: public_key)
        ::Namespaces::AgentFleet::PROJECTS.each_key { |name| commit(fleet.public_send(name), content, name) }
        fleet.update!(status: :ready, token: nil, last_error: nil)
      end

      private

      attr_reader :fleet, :user

      def create_projects
        ::Namespaces::AgentFleet::PROJECTS.each do |name, path|
          next if fleet.public_send(name)

          fleet.update!(name => adoptable_project(path) || create_project(path))
        end
      end

      def adoptable_project(path)
        project = ::Project.find_by_full_path("#{fleet.namespace.full_path}/#{path}")
        project if project && project.creator_id == user.id && project.empty_repo?
      end

      def create_project(path)
        group = fleet.namespace
        project = ::Projects::CreateService.new(user, name: path, path: path, namespace_id: group.id,
          organization_id: group.organization_id, visibility_level: ::Gitlab::VisibilityLevel::PRIVATE,
          auto_devops_attributes: { enabled: false }).execute
        raise Error, "#{path}: #{project.errors.full_messages.to_sentence}" unless project.persisted?

        project
      end

      def protect(project)
        branch = project.default_branch_or_main
        existing = project.protected_branches.find_by_name(branch)
        return if existing && maintainers_only?(existing)

        ::ProtectedBranches::DestroyService.new(project, user).execute(existing) if existing
        maintainers = [{ access_level: ::Gitlab::Access::MAINTAINER }]
        protection = ::ProtectedBranches::CreateService.new(project, user, name: branch,
          push_access_levels_attributes: maintainers, merge_access_levels_attributes: maintainers).execute
        raise Error, "#{project.path}: #{protection.errors.full_messages.to_sentence}" unless protection.persisted?
      end

      def maintainers_only?(protected_branch)
        levels = protected_branch.push_access_levels + protected_branch.merge_access_levels
        levels.all? { |level| level.access_level >= ::Gitlab::Access::MAINTAINER }
      end

      def public_key
        project = fleet.fleet_project
        variable = project.variables.find_by_key(KEY_VARIABLE) || create_key(project)
        ::Gitlab::AgentFleet::Keys.public_key(variable.value)
      end

      def create_key(project)
        variable = ::Ci::ChangeVariableService.new(container: project, current_user: user, params: {
          action: :create,
          variable_params: { key: KEY_VARIABLE, value: ::Gitlab::AgentFleet::Keys.generate,
                             protected: true, masked: true, raw: true, environment_scope: '*' }
        }).execute
        raise Error, "#{KEY_VARIABLE}: #{variable.errors.full_messages.to_sentence}" unless variable.persisted?

        variable
      end

      def commit(project, content, name)
        return unless project.empty_repo?

        branch = project.default_branch_or_main
        actions = content.files(name).map { |path, text| { action: :create, file_path: path, content: text } }
        result = ::Files::MultiService.new(project, user, branch_name: branch, start_branch: branch,
          commit_message: 'Create the agents fleet', actions: actions).execute
        raise Error, "#{project.path}: #{result[:message]}" unless result[:status] == :success
      end
    end
  end
end
