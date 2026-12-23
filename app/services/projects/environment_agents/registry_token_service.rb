# frozen_string_literal: true

module Projects
  module EnvironmentAgents
    # Lets the namespace of an environment pull the images of its project from the GitLab container registry.
    # The agent of GitLab only gives kubectl access: the registry needs its own credentials, so each environment
    # has a deploy token (read_registry, one project) which expires, and the platform pipeline stores it as the
    # image pull secret of the namespace. The token is replaced before it expires (RegistryRenewalWorker).
    class RegistryTokenService
      Error = Class.new(StandardError)
      Credentials = Struct.new(:registry, :user, :password, keyword_init: true)

      def self.token_name(agent_name)
        "env-agent-#{agent_name}"
      end

      # True when the environment has no deploy token which is valid for longer than the renewal margin.
      def self.due?(record)
        !record.project.deploy_tokens.active.where(name: token_name(record.agent_name))
          .exists?(['expires_at > ?', ::Gitlab::EnvironmentAgent::Cluster::REGISTRY_RENEW_BEFORE.from_now])
      end

      # Has the platform pipeline put back the reference to the image pull secret in the environments which lost it.
      def self.check_references(platform, user:)
        run_pipeline(platform, user, ENV_AGENT_ACTION: 'registry-check')
      end

      def self.run_pipeline(platform, user, variables)
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end

      def initialize(record, user:)
        @record = record
        @user = user
      end

      # A new token, the previous ones revoked. Nothing is revoked when the new one cannot be created.
      def issue
        project = record.project
        name = self.class.token_name(record.agent_name)
        old = project.deploy_tokens.where(name: name).active.to_a
        result = ::Projects::DeployTokens::CreateService.new(project, user, {
          name: name, read_registry: true,
          expires_at: ::Gitlab::EnvironmentAgent::Cluster::REGISTRY_TOKEN_TTL.from_now.to_date.iso8601
        }).execute
        raise Error, "#{name}: #{result[:message]}" unless result[:status] == :success

        token = result[:deploy_token]
        old.each(&:revoke!)
        Credentials.new(registry: ::Gitlab.config.registry.host_port, user: token.username, password: token.token)
      end

      # Issues a token and has the platform pipeline store it in the namespace.
      def renew
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        raise Error, 'The platform project does not exist' unless platform

        variables = ::Gitlab::EnvironmentAgent::Cluster.pipeline_variables(action: 'registry',
          namespace: record.namespace, agent_name: record.agent_name, registry: issue)
        self.class.run_pipeline(platform, user, variables)
      end

      # The environment is gone or stopped for good: the credentials go with it.
      def revoke
        record.project.deploy_tokens.where(name: self.class.token_name(record.agent_name)).active.each(&:revoke!)
      end

      private

      attr_reader :record, :user
    end
  end
end
