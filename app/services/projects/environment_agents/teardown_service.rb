# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Removes the cluster access of an environment.
    #
    # suspend (environment stopped, reversible): revoke the agent tokens and scale agentk down.
    #   The namespace, its data and the GitLab agent are kept; starting the environment again
    #   provisions it again.
    # delete (environment deleted or project removed): drop the agent and its config, remove
    #   agentk and, only when K8S_PURGE_ON_DELETE=true, the namespace itself.
    #
    # It works from names only, because the state row may already be gone with the project.
    class TeardownService
      Error = Class.new(StandardError)
      MODES = %w[suspend delete].freeze

      # Stateless: deleting a project removes its rows, so agents are found by their name prefix.
      def self.delete_all_for_project(project_id)
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        return unless platform

        prefix = ::Gitlab::EnvironmentAgent::Naming.project_prefix(project_id)
        platform.cluster_agents.where('name LIKE ?', "#{ApplicationRecord.sanitize_sql_like(prefix)}%")
          .pluck(:name).each do |name|
          new(project_id: project_id, agent_name: name, mode: 'delete').execute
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

        ::Gitlab::EnvironmentAgent::Cluster.ensure_maintainer(platform, user)
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          agent = platform.cluster_agents.find_by_name(agent_name)
          mode == 'delete' ? delete(agent) : suspend(agent)
        end
      end

      private

      attr_reader :project_id, :agent_name, :mode

      def platform
        @platform ||= ::Gitlab::EnvironmentAgent::Cluster.platform_project
      end

      def user
        @user ||= ::Users::Internal.in_organization(platform.organization_id).admin_bot
      end

      def suspend(agent)
        agent&.agent_tokens&.find_each(&:revoked!)
        run_pipeline('suspend')
        state&.update!(status: :pending)
      end

      def delete(agent)
        state&.update!(status: :deleting)
        remove_config
        agent&.agent_tokens&.find_each(&:revoked!)
        run_pipeline('delete')
        destroy_agent(agent)
        state&.destroy!
      end

      def state
        ::Projects::EnvironmentAgent.where(project_id: project_id).detect { |record| record.agent_name == agent_name }
      end

      def remove_config
        path = ::Gitlab::EnvironmentAgent::Cluster.config_path(agent_name)
        branch = platform.default_branch_or_main
        return unless platform.repository.blob_at(branch, path)

        result = ::Files::MultiService.new(platform, user, branch_name: branch, start_branch: branch,
          commit_message: "Remove the agent #{agent_name} [ci skip]",
          actions: [{ action: :delete, file_path: path }]).execute
        raise Error, "#{platform.path}: #{result[:message]}" unless result[:status] == :success
      end

      def destroy_agent(agent)
        return unless agent

        result = ::Clusters::Agents::DeleteService.new(platform, user, { cluster_agent: agent }).execute
        raise Error, "#{agent_name}: #{Array(result.message).to_sentence}" unless result.success?
      end

      def run_pipeline(action)
        # The namespace has the same name as the agent.
        variables = ::Gitlab::EnvironmentAgent::Cluster.pipeline_variables(action: action, namespace: agent_name,
          agent_name: agent_name)
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end
    end
  end
end
