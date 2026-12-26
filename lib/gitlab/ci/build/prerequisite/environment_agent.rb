# frozen_string_literal: true

module Gitlab
  module Ci
    module Build
      module Prerequisite
        # Holds a deployment job until the Kubernetes agent of its environment is ready,
        # creating it on first use. Failing to get it ready in time drops the job with
        # :unmet_prerequisites; retrying the job resumes the (idempotent) provisioning.
        class EnvironmentAgent < Base
          LimitReached = Class.new(StandardError)

          WAIT_SECONDS = 300
          POLL_SECONDS = 5

          def unmet?
            return false unless enabled? && build.deployment_job?
            return false if own_agent? # the job names its agent itself: nothing for the platform to prepare

            !ready?
          end

          def complete!
            return unless unmet?

            enforce_limit!
            record = ::Projects::EnvironmentAgent.for_environment!(environment)
            record.update!(status: :pending) if record.status_failed?
            wait_until_ready(record)
          rescue ::Projects::EnvironmentAgents::ProvisionService::ProtectedBranchError => e
            build.trace.set("#{e.message}\n") # what to do about it: the job is dropped with :unmet_prerequisites only
            raise
          end

          private

          def enabled?
            ENV['K8S_ENVIRONMENT_AGENTS'] != 'false' && platform_project &&
              build.project_id != platform_project.id
          end

          # `environment: kubernetes: agent:` in .gitlab-ci.yml (the agents fleet does it): the project has its own agent
          def own_agent?
            build.options.to_h.deep_symbolize_keys.dig(:environment, :kubernetes, :agent).present?
          end

          def platform_project
            ::Gitlab::EnvironmentAgent::Cluster.platform_project
          end

          def environment
            build.persisted_environment
          end

          def ready?
            return true unless environment

            ::Projects::EnvironmentAgent
              .status_ready.exists?(project_id: build.project_id, environment_slug: environment.slug)
          end

          # Nothing is provisioned over the limit. The message goes to the job log, the job is dropped
          # with :unmet_prerequisites by Ci::PrepareBuildService.
          def enforce_limit!
            max = ::Gitlab::EnvironmentAgent::Cluster.max_environments
            others = ::Projects::EnvironmentAgent.counting_toward_limit
              .where(project_id: build.project_id).where.not(environment_slug: environment.slug).count
            return if others < max

            message = "Cannot provision the environment '#{environment.name}': this project already has " \
              "#{others} environments with a Kubernetes agent (maximum #{max}, set by K8S_MAX_ENVIRONMENTS). " \
              'Stop or delete an environment, or ask an administrator to raise the limit.'
            build.trace.set("#{message}\n")
            raise LimitReached, message
          end

          def wait_until_ready(record)
            deadline = Time.current + WAIT_SECONDS
            loop do
              result = ::Projects::EnvironmentAgents::ProvisionService.new(record).execute
              return if result.state == :ready

              raise "The agent of the environment #{environment.name} is not ready" if Time.current >= deadline

              sleep POLL_SECONDS
              record.reload
            end
          end
        end
      end
    end
  end
end
