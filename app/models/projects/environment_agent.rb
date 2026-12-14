# frozen_string_literal: true

module Projects
  # State of the Kubernetes agent of one (project, environment) pair.
  # The row outlives the Environment record (environment_id is nullified) so that the
  # cluster side can be torn down after the environment is deleted.
  class EnvironmentAgent < ApplicationRecord
    self.table_name = 'project_environment_agents'

    belongs_to :project
    belongs_to :environment, optional: true
    belongs_to :cluster_agent, class_name: 'Clusters::Agent', optional: true

    # pending: waiting to be provisioned, ready: agent connected and namespace usable,
    # failed: retries exhausted, deleting: environment gone, cluster side being removed,
    # provisioning: platform pipeline triggered, waiting for agentk to connect
    enum :status, { pending: 0, ready: 1, failed: 2, deleting: 3, provisioning: 4 }, prefix: true

    validates :environment_slug, presence: true, length: { maximum: 255 },
      uniqueness: { scope: :project_id }
    validates :namespace, presence: true, length: { maximum: 63 }

    scope :for_project, ->(project) { where(project_id: project.id) }

    # Agents provisioned or being provisioned for an environment which is not stopped. Stopped
    # environments (suspended), deleted ones and failed provisionings do not count.
    scope :counting_toward_limit, -> do
      where(status: [:pending, :provisioning, :ready]).joins(:environment).where.not(environments: { state: 'stopped' })
    end

    # Returns the row of the environment, creating it as pending when missing.
    def self.for_environment!(environment)
      slug = environment.slug
      find_or_create_by!(project_id: environment.project_id, environment_slug: slug) do |agent|
        agent.environment_id = environment.id
        agent.namespace = ::Gitlab::EnvironmentAgent::Naming.namespace(environment.project_id, slug)
      end
    end

    # Hooks called by Environment (stop) and Environments::DestroyService. Both are no-ops
    # for environments that never had an agent.
    def self.environment_stopped(environment)
      record = find_by(project_id: environment.project_id, environment_slug: environment.slug)
      return unless record

      ::Projects::EnvironmentAgents::TeardownWorker.perform_async(record.project_id, record.agent_name, 'suspend')
    end

    def self.environment_destroyed(environment)
      record = find_by(project_id: environment.project_id, environment_slug: environment.slug)
      return unless record

      ::Projects::EnvironmentAgents::TeardownWorker.perform_async(record.project_id, record.agent_name, 'delete')
    end

    def agent_name
      ::Gitlab::EnvironmentAgent::Naming.agent_name(project_id, environment_slug)
    end

    # The agent is registered in the platform project, so that is the project path of the context.
    def kube_context
      ::Gitlab::EnvironmentAgent::Naming.kube_context(
        ::Gitlab::EnvironmentAgent::Cluster.platform_path, project_id, environment_slug)
    end
  end
end
