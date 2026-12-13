# frozen_string_literal: true

module Gitlab
  module AgentFleet
    module Cluster
      PLATFORM_PROJECT = 'platform'
      FLEET_AGENT = 'fleet'
      VIEWER_AGENT = 'viewer'
      ENVIRONMENT = 'production'
      IMAGE = 'ghcr.io/fluxcd/flux-cli:v2.10.2'
      MAX_NAMESPACE_LENGTH = 63

      class << self
        def namespace_for(group)
          name = "fleet-#{group.full_path.downcase.gsub(/[^a-z0-9]+/, '-')}".sub(/-+\z/, '')
          return name if name.length <= MAX_NAMESPACE_LENGTH

          "#{name[0, MAX_NAMESPACE_LENGTH - 9].sub(/-+\z/, '')}-#{Digest::SHA256.hexdigest(group.full_path)[0, 8]}"
        end

        def platform_path
          "#{ENV.fetch('K8S_ADMIN_GROUP', 'k8s-admins')}/#{PLATFORM_PROJECT}"
        end

        def platform_project
          ::Project.find_by_full_path(platform_path)
        end
      end
    end
  end
end
