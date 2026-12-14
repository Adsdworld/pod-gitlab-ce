# frozen_string_literal: true

module Gitlab
  module Ci
    module Build
      module Prerequisite
        # Holds a deployment job until the Kubernetes agent of its environment is ready,
        # creating it on first use. Failing to get it ready in time drops the job with
        # :unmet_prerequisites; retrying the job resumes the (idempotent) provisioning.
        class EnvironmentAgent < Base
          WAIT_SECONDS = 300
          POLL_SECONDS = 5

          def unmet?
            return false unless enabled? && build.deployment_job?

            !ready?
          end

          def complete!
            return unless unmet?

            record = ::Projects::EnvironmentAgent.for_environment!(environment)
            record.update!(status: :pending) if record.status_failed?
            wait_until_ready(record)
          end

          private

          def enabled?
            ENV['K8S_ENVIRONMENT_AGENTS'] != 'false' && platform_project &&
              build.project_id != platform_project.id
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
