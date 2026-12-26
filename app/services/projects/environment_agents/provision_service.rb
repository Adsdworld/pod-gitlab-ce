# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Creates the GitLab agent of one (project, environment) pair, in the project itself, and asks the platform
    # pipeline to deploy it in its own namespace. Idempotent: every step checks what exists.
    #
    # pending/failed -> (agent, config, token, platform pipeline) -> provisioning
    # provisioning   -> ready once agentk has connected, otherwise Result#waiting
    class ProvisionService
      Error = Class.new(StandardError)
      ProtectedBranchError = Class.new(Error)
      Result = Struct.new(:state, keyword_init: true) # :ready or :waiting

      def initialize(record, user: nil)
        @record = record
        @user = user
      end

      def execute
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) { run }
      end

      # Brings an agent which is already running up to date: its configuration and the link of its environment.
      def sync
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          agent = record.cluster_agent
          next unless agent&.project_id == project.id

          publish_group
          link_environment(agent)
          commit_config
        end
      end

      private

      attr_reader :record

      def user
        @user ||= ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
      end

      def run
        raise Error, 'The platform project does not exist' unless platform
        return await_connection if record.status_provisioning?

        ::Gitlab::EnvironmentAgent::Cluster.ensure_maintainer(project, user)
        publish_group
        agent = ensure_agent
        link_environment(agent)
        commit_config
        deploy(agent)
        record.update!(status: :provisioning, last_error: nil)
        Result.new(state: :waiting)
      end

      # The application project: it holds the agent and its configuration, the platform only runs the pipelines
      # that prepare the cluster (GitLab authorizes an agent for the projects of its own top-level group only).
      def project
        record.project
      end

      # Caddy serves *.<group>.apps.k3s.<domain>, with a certificate, for the groups of this list only
      def publish_group
        ::Gitlab::AppHosts.add(project.root_ancestor.path.downcase)
      end

      def platform
        @platform ||= ::Gitlab::EnvironmentAgent::Cluster.platform_project
      end

      def await_connection
        if record.cluster_agent&.project_id == project.id && record.cluster_agent.connected?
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
        current = record.cluster_agent if record.cluster_agent&.project_id == project.id # not one registered in the platform
        agent = current || project.cluster_agents.find_by_name(record.agent_name) ||
          ::Clusters::Agents::CreateService.new(project, user, { name: record.agent_name }).execute[:cluster_agent]
        raise Error, "The GitLab agent #{record.agent_name} was not created" unless agent&.persisted?

        record.update!(cluster_agent: agent) unless record.cluster_agent_id == agent.id
        agent
      end

      # The environment page shows the Kubernetes overview of the agent and namespace it is linked to.
      def link_environment(agent)
        environment = record.environment || project.environments.find_by_slug(record.environment_slug)
        return unless environment
        # an agent chosen elsewhere (environment:kubernetes:agent of the CI, or by hand) is left as it is
        return if environment.cluster_agent_id && environment.cluster_agent_id != agent.id
        return if environment.cluster_agent_id == agent.id && environment.kubernetes_namespace == record.namespace

        environment.update(cluster_agent: agent, kubernetes_namespace: record.namespace)
        record.update!(last_error: "environment: #{environment.errors.full_messages.to_sentence}".truncate(255)) if environment.errors.any?
      end

      def commit_config
        path = ::Gitlab::EnvironmentAgent::Cluster.config_path(record.agent_name)
        text = ::Gitlab::EnvironmentAgent::Cluster.config_yaml(
          project_path: project.full_path, environment_slug: record.environment_slug)
        branch = project.default_branch_or_main
        existing = project.repository.blob_at(branch, path)
        return if existing&.data == text

        unless ::Gitlab::UserAccess.new(user, container: project).can_push_to_branch?(branch)
          raise ProtectedBranchError, "The branch #{branch} of #{project.full_path} is protected against pushes. " \
            "Add the file #{path} to it with a merge request, then retry the job. Its content:\n#{text}"
        end

        result = ::Files::MultiService.new(project, user, branch_name: branch, start_branch: branch,
          commit_message: "Configure the agent #{record.agent_name} [ci skip]",
          actions: [{ action: existing ? :update : :create, file_path: path, content: text }]).execute
        raise Error, "#{project.path}: #{result[:message]}" unless result[:status] == :success
      end

      def deploy(agent)
        agent.agent_tokens.find_each(&:revoked!)
        token = ::Clusters::AgentTokens::CreateService.new(agent: agent, current_user: user,
          params: { name: record.agent_name }).execute
        raise Error, token.message if token.error?

        variables = ::Gitlab::EnvironmentAgent::Cluster.pipeline_variables(action: 'apply',
          namespace: record.namespace, agent_name: record.agent_name, owner: project.root_ancestor.path,
          token: token.payload[:secret],
          registry: ::Projects::EnvironmentAgents::RegistryTokenService.new(record, user: user).issue)
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end
    end
  end
end
