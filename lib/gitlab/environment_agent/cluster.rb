# frozen_string_literal: true

module Gitlab
  module EnvironmentAgent
    # Everything the cluster side of a per-environment agent needs, derived from the platform project.
    # The agents are registered in the platform project and authorize the application project
    # (and only its environment) in .gitlab/agents/<name>/config.yaml, so developers cannot widen it.
    module Cluster
      DEFAULT_PROTECTED = 'production'
      CONFIG_DIRECTORY = '.gitlab/agents'
      CONNECTION_TIMEOUT = 10.minutes
      POLL_INTERVAL = 15.seconds
      DEFAULT_MAX_ENVIRONMENTS = 10

      class << self
        def platform_project
          ::Gitlab::AgentFleet::Cluster.platform_project
        end

        # The internal admin is no member of the platform project, and its branch is protected: without a role
        # the commits of the agents configuration are refused. Idempotent.
        def ensure_maintainer(platform, user)
          return if platform.team.member?(user, ::Gitlab::Access::MAINTAINER)

          platform.add_maintainer(user)
        end

        def config_path(agent_name)
          "#{CONFIG_DIRECTORY}/#{agent_name}/config.yaml"
        end

        # Slugs, comma separated, whose agent only serves protected branches.
        def protected_slugs
          ENV.fetch('K8S_PROTECTED_ENVIRONMENTS', DEFAULT_PROTECTED).split(',').map(&:strip).compact_blank
        end

        # Environments of one project which may have an agent at the same time (K8S_MAX_ENVIRONMENTS).
        def max_environments
          value = Integer(ENV['K8S_MAX_ENVIRONMENTS'].to_s, 10, exception: false)
          value && value > 0 ? value : DEFAULT_MAX_ENVIRONMENTS
        end

        def protected?(slug)
          protected_slugs.include?(slug)
        end

        # Namespaces are kept on delete unless K8S_PURGE_ON_DELETE=true, so data survives a mistake.
        def purge_on_delete?
          ENV['K8S_PURGE_ON_DELETE'] == 'true'
        end

        def config_yaml(project_path:, environment_slug:)
          access = { 'id' => project_path, 'environments' => [environment_slug] }
          access['protected_branches_only'] = true if protected?(environment_slug)
          YAML.dump('ci_access' => { 'projects' => [access] })
        end

        # Actions: apply, suspend, delete. Variables read by the platform pipeline job (see .00-pod/image/platform/.gitlab-ci.yml).
        def pipeline_variables(action:, namespace:, agent_name:, owner: nil, token: nil)
          vars = { ENV_AGENT_ACTION: action, ENV_AGENT_NAMESPACE: namespace, ENV_AGENT_NAME: agent_name }
          vars[:ENV_AGENT_TOKEN] = token if token
          vars[:ENV_AGENT_OWNER] = owner if owner
          vars[:ENV_AGENT_PURGE] = 'true' if action == 'delete' && purge_on_delete?
          vars
        end
      end
    end
  end
end
