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
        content = ::Gitlab::AgentFleet::Content.new(fleet: fleet, public_key: public_key, backup_token: backup_token)
        prepare_deployment if ::Gitlab::EnvironmentAgent::Cluster.platform_project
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

      def prepare_deployment
        project = fleet.fleet_project
        read_access(project, 'FLEET')
        read_access(fleet.agents_project, 'AGENTS')
        set_variable('FLEET_NAMESPACE', namespace, masked: false)
        return unless project.empty_repo?

        prepare_namespace(agent_token(project, ::Gitlab::AgentFleet::Cluster::FLEET_AGENT),
          agent_token(project, ::Gitlab::AgentFleet::Cluster::VIEWER_AGENT))
      end

      def namespace
        ::Gitlab::AgentFleet::Cluster.namespace_for(fleet.namespace)
      end

      def read_access(project, prefix)
        return if fleet.fleet_project.variables.find_by_key("#{prefix}_READ_TOKEN")

        result = ::Projects::DeployTokens::CreateService.new(project, user,
          { name: 'agents-fleet', read_repository: true }).execute
        raise Error, "#{project.path}: #{result[:message]}" unless result[:status] == :success

        token = result[:deploy_token]
        set_variable("#{prefix}_READ_USER", token.username, masked: false)
        set_variable("#{prefix}_READ_TOKEN", token.token, masked: true)
      end

      def set_variable(key, value, masked:)
        project = fleet.fleet_project
        return if project.variables.find_by_key(key)

        variable = ::Ci::ChangeVariableService.new(container: project, current_user: user, params: {
          action: :create,
          variable_params: { key: key, value: value, protected: true, masked: masked, raw: true,
                             environment_scope: '*' }
        }).execute
        raise Error, "#{key}: #{variable.errors.full_messages.to_sentence}" unless variable.persisted?
      end

      def agent_token(project, name)
        agent = project.cluster_agents.find_by_name(name) ||
          ::Clusters::Agents::CreateService.new(project, user, { name: name }).execute[:cluster_agent]
        raise Error, "The GitLab agent #{name} of the fleet was not created" unless agent&.persisted?

        agent.agent_tokens.find_each(&:revoked!)
        result = ::Clusters::AgentTokens::CreateService.new(agent: agent, current_user: user,
          params: { name: name }).execute
        raise Error, result.message if result.error?

        result.payload[:secret]
      end

      def prepare_namespace(token, viewer_token)
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        root_group = fleet.namespace.root_ancestor
        variables = { FLEET_NAMESPACE: namespace, FLEET_OWNER: root_group.path,
                      FLEET_URL: fleet.fleet_project.http_url_to_repo, FLEET_AGENT_TOKEN: token,
                      FLEET_VIEWER_TOKEN: viewer_token }
        result = ::Ci::CreatePipelineService.new(platform, ::User.find_by_username!('root'),
          ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end

      def backup_token
        return unless fleet.fleet_project.empty_repo?

        result = ::ResourceAccessTokens::CreateService.new(user, fleet.data_project,
          { name: 'agents-backup', scopes: ['write_repository'], access_level: ::Gitlab::Access::DEVELOPER,
            expires_at: 364.days.from_now.to_date }).execute
        raise Error, "agents-data: #{result.message}" unless result.success?

        result.payload[:access_token].token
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
