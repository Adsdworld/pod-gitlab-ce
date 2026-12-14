# frozen_string_literal: true

module Gitlab
  module EnvironmentAgent
    # Pure naming rules for the GitLab agent of a (project, environment) pair.
    # Everything here is deterministic and free of I/O.
    module Naming
      NAMESPACE_PREFIX = 'p'
      # RFC 1123 labels are 63 characters; 3 are kept for the gl- prefix of the namespace that runs agentk.
      MAX_LABEL_LENGTH = 60
      CONNECTORS_PREFIX = 'gl-'
      HASH_LENGTH = 8
      FALLBACK_SLUG = 'env'

      class << self
        # Kubernetes namespace holding every app of one environment of one project.
        # The project id keeps it unique and stable when the project is renamed or moved.
        def namespace(project_id, environment_slug)
          label("#{NAMESPACE_PREFIX}#{Integer(project_id)}", environment_slug)
        end

        # Name of the GitLab agent registered in the project (same rules as the namespace).
        def agent_name(project_id, environment_slug)
          namespace(project_id, environment_slug)
        end

        # Value of KUBE_CONTEXT for a job: "<project path>:<agent name>".
        def kube_context(project_path, project_id, environment_slug)
          "#{project_path}:#{agent_name(project_id, environment_slug)}"
        end

        # Agents (and namespaces) of a project all start with this prefix; the trailing dash
        # keeps p1- apart from p12-.
        def project_prefix(project_id)
          "#{NAMESPACE_PREFIX}#{Integer(project_id)}-"
        end

        # Namespace running agentk, next to (not inside) the application namespace.
        def connectors_namespace(project_id, environment_slug)
          "#{CONNECTORS_PREFIX}#{namespace(project_id, environment_slug)}"
        end

        def sanitize(slug)
          cleaned = slug.to_s.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-+|-+\z/, '')
          cleaned.empty? ? FALLBACK_SLUG : cleaned
        end

        private

        def label(prefix, slug)
          cleaned = sanitize(slug)
          name = "#{prefix}-#{cleaned}"
          return name if name.length <= MAX_LABEL_LENGTH && cleaned == slug.to_s

          # Anything altered or too long gets a hash of the original so that two different
          # slugs can never collapse to the same name.
          digest = Digest::SHA256.hexdigest(slug.to_s)[0, HASH_LENGTH]
          room = MAX_LABEL_LENGTH - prefix.length - HASH_LENGTH - 2
          "#{prefix}-#{cleaned[0, room].sub(/-+\z/, '')}-#{digest}"
        end
      end
    end
  end
end
