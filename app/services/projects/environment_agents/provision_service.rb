# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Creates the GitLab agent of one (project, environment) pair and asks the platform
    # pipeline to deploy it in its own namespace. Idempotent: every step checks what exists.
    #
    # pending/failed -> (agent, config, token, platform pipeline) -> provisioning
    # provisioning   -> ready once agentk has connected, otherwise Result#waiting
    class ProvisionService
      Error = Class.new(StandardError)
      Result = Struct.new(:state, keyword_init: true) # :ready or :waiting

      def initialize(record, user: nil)
        @record = record
        @user = user || ::Users::Internal.in_organization(record.project.organization_id).admin_bot
      end

      def execute
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) { run }
      end

      private

      attr_reader :record, :user

      def run
        raise Error, 'The platform project does not exist' unless platform
        return await_connection if record.status_provisioning?

        ::Gitlab::EnvironmentAgent::Cluster.ensure_maintainer(platform, user)
        agent = ensure_agent
        commit_config
        deploy(agent)
        record.update!(status: :provisioning, last_error: nil)
        Result.new(state: :waiting)
      end

      def platform
        @platform ||= ::Gitlab::EnvironmentAgent::Cluster.platform_project
      end

      def await_connection
        if record.cluster_agent&.connected?
          record.update!(status: :ready, last_error: nil)
          return Result.new(state: :ready)
        end

        # agentk never connected: go back to pending so that the next run deploys it again.
        if record.updated_at < ::Gitlab::EnvironmentAgent::Cluster::CONNECTION_TIMEOUT.ago
          record.update!(status: :pending, last_error: 'The agent did not connect in time')
        end

        Result.new(state: :waiting)
      end

      def ensure_agent
        agent = record.cluster_agent || platform.cluster_agents.find_by_name(record.agent_name) ||
          ::Clusters::Agents::CreateService.new(platform, user, { name: record.agent_name }).execute[:cluster_agent]
        raise Error, "The GitLab agent #{record.agent_name} was not created" unless agent&.persisted?

        record.update!(cluster_agent: agent) unless record.cluster_agent_id == agent.id
        agent
      end

      def commit_config
        path = ::Gitlab::EnvironmentAgent::Cluster.config_path(record.agent_name)
        text = ::Gitlab::EnvironmentAgent::Cluster.config_yaml(
          project_path: record.project.full_path, environment_slug: record.environment_slug)
        branch = platform.default_branch_or_main
        existing = platform.repository.blob_at(branch, path)
        return if existing&.data == text

        result = ::Files::MultiService.new(platform, user, branch_name: branch, start_branch: branch,
          commit_message: "Configure the agent #{record.agent_name} [ci skip]",
          actions: [{ action: existing ? :update : :create, file_path: path, content: text }]).execute
        raise Error, "#{platform.path}: #{result[:message]}" unless result[:status] == :success
      end

      def deploy(agent)
        agent.agent_tokens.find_each(&:revoked!)
        token = ::Clusters::AgentTokens::CreateService.new(agent: agent, current_user: user,
          params: { name: record.agent_name }).execute
        raise Error, token.message if token.error?

        variables = ::Gitlab::EnvironmentAgent::Cluster.pipeline_variables(action: 'apply',
          namespace: record.namespace, agent_name: record.agent_name, owner: record.project.root_ancestor.path,
          token: token.payload[:secret])
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end
    end
  end
end
