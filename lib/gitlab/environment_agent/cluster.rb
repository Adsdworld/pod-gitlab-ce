# frozen_string_literal: true

module Gitlab
  module EnvironmentAgent
    # Everything the cluster side of a per-environment agent needs. The agents are registered in the application
    # project itself and authorize it (and only its environment) in .gitlab/agents/<name>/config.yaml, read from the
    # default branch: GitLab authorizes an agent for the projects of its own top-level group only. The platform
    # project runs the pipelines that prepare the cluster.
    module Cluster
      # The project whose pipelines prepare the cluster, in a group of its own (K8S_PLATFORM_GROUP) where only root is a
      # member: its agent has rights on the whole cluster. It is not in k8s-admins, whose members are users who see or
      # administer the cluster, not a place for the code of the stack.
      DEFAULT_PLATFORM_GROUP = 'k8s-platform'
      PLATFORM_PROJECT = 'platform'
      DEFAULT_PROTECTED = 'production'
      CONFIG_DIRECTORY = '.gitlab/agents'
      CONNECTION_TIMEOUT = 10.minutes
      POLL_INTERVAL = 15.seconds
      DEFAULT_MAX_ENVIRONMENTS = 10
      # Deploy token (read_registry) which lets the namespace of an environment pull the images of its project.
      REGISTRY_TOKEN_TTL = 30.days
      REGISTRY_RENEW_BEFORE = 10.days

      class << self
        def platform_project
          ::Project.find_by_full_path(platform_path)
        end

        def platform_group_path
          ENV.fetch('K8S_PLATFORM_GROUP', DEFAULT_PLATFORM_GROUP)
        end

        def platform_path
          "#{platform_group_path}/#{PLATFORM_PROJECT}"
        end

        # The user the services act as in the platform project: its owner (root), who can push to its protected
        # branch. The internal admin bot cannot, whatever its role: it is refused to push code.
        def service_user(platform)
          platform.first_owner
        end

        # The service user commits the configuration of the agents to the default branch of the application
        # projects, which is protected: it needs the role of a Maintainer there. Idempotent.
        def ensure_maintainer(project, user)
          return if project.team.member?(user, ::Gitlab::Access::MAINTAINER)

          project.add_maintainer(user)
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

        # Deleting an environment deletes its namespace, so that the cluster follows GitLab, except for the protected
        # environments (production by default): their data is only removed by hand. K8S_PURGE_ON_DELETE=false keeps
        # every namespace.
        def purge_on_delete?(slug = nil)
          ENV['K8S_PURGE_ON_DELETE'] != 'false' && !(slug && protected?(slug))
        end

        def config_yaml(project_path:, environment_slug:)
          access = { 'id' => project_path, 'environments' => [environment_slug] }
          access['protected_branches_only'] = true if protected?(environment_slug)
          # user_access: the Kubernetes overview of the environment (pods, Flux) reads the cluster through the agent
          YAML.dump('ci_access' => { 'projects' => [access] },
            'user_access' => { 'access_as' => { 'agent' => {} }, 'projects' => [{ 'id' => project_path }] })
        end

        # The cluster side of a deleted project: every namespace whose name starts with the prefix.
        def project_pipeline_variables(prefix:)
          vars = { ENV_AGENT_ACTION: 'delete-project', ENV_AGENT_PREFIX: prefix }
          vars[:ENV_AGENT_PURGE] = 'true' if purge_on_delete?
          vars[:ENV_AGENT_PROTECTED] = protected_slugs.join(',')
          vars
        end

        # Actions: apply, suspend, delete. Variables read by the platform pipeline job (see .00-pod/image/platform/.gitlab-ci.yml).
        def pipeline_variables(action:, namespace:, agent_name:, owner: nil, token: nil, registry: nil, slug: nil)
          vars = { ENV_AGENT_ACTION: action, ENV_AGENT_NAMESPACE: namespace, ENV_AGENT_NAME: agent_name }
          vars[:ENV_AGENT_TOKEN] = token if token
          vars[:ENV_AGENT_OWNER] = owner if owner
          if registry
            vars[:ENV_AGENT_REGISTRY] = registry.registry
            vars[:ENV_AGENT_REGISTRY_USER] = registry.user
            vars[:ENV_AGENT_REGISTRY_TOKEN] = registry.password
          end
          vars[:ENV_AGENT_PURGE] = 'true' if action == 'delete' && purge_on_delete?(slug)
          vars
        end
      end
    end
  end
end
