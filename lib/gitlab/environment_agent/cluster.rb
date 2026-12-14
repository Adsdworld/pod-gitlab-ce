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

      class << self
        def platform_project
          ::Gitlab::AgentFleet::Cluster.platform_project
        end

        def config_path(agent_name)
          "#{CONFIG_DIRECTORY}/#{agent_name}/config.yaml"
        end

        # Slugs, comma separated, whose agent only serves protected branches.
        def protected_slugs
          ENV.fetch('K8S_PROTECTED_ENVIRONMENTS', DEFAULT_PROTECTED).split(',').map(&:strip).compact_blank
        end

        def protected?(slug)
          protected_slugs.include?(slug)
        end

        # Default environments, comma separated, pre-provisioned for every project (informational for now).
        def default_environments
          ENV.fetch('K8S_DEFAULT_ENVIRONMENTS', 'preproduction,production').split(',').map(&:strip).compact_blank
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
        def pipeline_variables(action:, namespace:, agent_name:, token: nil)
          vars = { ENV_AGENT_ACTION: action, ENV_AGENT_NAMESPACE: namespace, ENV_AGENT_NAME: agent_name }
          vars[:ENV_AGENT_TOKEN] = token if token
          vars[:ENV_AGENT_PURGE] = 'true' if action == 'delete' && purge_on_delete?
          vars
        end
      end
    end
  end
end
