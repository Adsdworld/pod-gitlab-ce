# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Removes the cluster access of an environment.
    #
    # suspend (environment stopped, reversible): revoke the agent tokens and scale agentk down.
    #   The namespace, its data and the GitLab agent are kept; starting the environment again
    #   provisions it again.
    # delete (environment deleted): drop the agent and its config from the project, remove agentk
    #   and, only when K8S_PURGE_ON_DELETE=true, the namespace itself.
    #
    # It works from names only, because the state row may already be gone with the project.
    class TeardownService
      Error = Class.new(StandardError)
      MODES = %w[suspend delete].freeze

      # A deleted project takes its agents, their configuration and its state rows along: what is left is the cluster
      # side, found by the prefix of the names of its namespaces. One platform pipeline removes it.
      def self.delete_all_for_project(project_id)
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        return unless platform

        user = ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
        variables = ::Gitlab::EnvironmentAgent::Cluster.project_pipeline_variables(
          prefix: ::Gitlab::EnvironmentAgent::Naming.project_prefix(project_id))
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
            variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
            .execute(:api, ignore_skip_ci: true)
          raise Error, "platform: #{result.message}" if result.error?
        end
      end

      def initialize(project_id:, agent_name:, mode:, user: nil)
        raise ArgumentError, "Unknown mode #{mode}" unless MODES.include?(mode)

        # Guards against a name that is not an agent of this project.
        unless agent_name.start_with?(::Gitlab::EnvironmentAgent::Naming.project_prefix(project_id))
          raise ArgumentError, "#{agent_name} is not an agent of project #{project_id}"
        end

        @project_id = project_id
        @agent_name = agent_name
        @mode = mode
        @user = user
      end

      def execute
        return unless platform

        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          ::Gitlab::EnvironmentAgent::Cluster.ensure_maintainer(project, user) if project
          agent = project&.cluster_agents&.find_by_name(agent_name)
          mode == 'delete' ? delete(agent) : suspend(agent)
        end
      end

      private

      attr_reader :project_id, :agent_name, :mode

      def platform
        @platform ||= ::Gitlab::EnvironmentAgent::Cluster.platform_project
      end

      # nil when the project is gone
      def project
        @project ||= ::Project.find_by_id(project_id)
      end

      def user
        @user ||= ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
      end

      def suspend(agent)
        agent&.agent_tokens&.find_each(&:revoked!)
        revoke_registry_token
        run_pipeline('suspend')
        state&.update!(status: :pending)
      end

      def delete(agent)
        state&.update!(status: :deleting)
        remove_config
        agent&.agent_tokens&.find_each(&:revoked!)
        revoke_registry_token
        run_pipeline('delete')
        destroy_agent(agent)
        state&.destroy!
      end

      def revoke_registry_token
        return unless project && state

        ::Projects::EnvironmentAgents::RegistryTokenService.new(state, user: user).revoke
      end

      def state
        ::Projects::EnvironmentAgent.where(project_id: project_id).detect { |record| record.agent_name == agent_name }
      end

      def remove_config
        return unless project

        path = ::Gitlab::EnvironmentAgent::Cluster.config_path(agent_name)
        branch = project.default_branch_or_main
        return unless project.repository.blob_at(branch, path)
        # Left there when nobody can push to the branch: without its agent, the file gives access to nothing.
        return unless ::Gitlab::UserAccess.new(user, container: project).can_push_to_branch?(branch)

        result = ::Files::MultiService.new(project, user, branch_name: branch, start_branch: branch,
          commit_message: "Remove the agent #{agent_name} [ci skip]",
          actions: [{ action: :delete, file_path: path }]).execute
        raise Error, "#{project.path}: #{result[:message]}" unless result[:status] == :success
      end

      def destroy_agent(agent)
        return unless agent

        result = ::Clusters::Agents::DeleteService.new(container: project, current_user: user,
          params: { cluster_agent: agent }).execute
        raise Error, "#{agent_name}: #{Array(result.message).to_sentence}" unless result.success?
      end

      def run_pipeline(action)
        # The namespace has the same name as the agent.
        slug = agent_name.delete_prefix(::Gitlab::EnvironmentAgent::Naming.project_prefix(project_id))
        variables = ::Gitlab::EnvironmentAgent::Cluster.pipeline_variables(action: action, namespace: agent_name, slug: slug,
          agent_name: agent_name)
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end
    end
  end
end
