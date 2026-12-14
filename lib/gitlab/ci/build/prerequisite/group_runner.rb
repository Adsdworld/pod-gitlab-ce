# frozen_string_literal: true

module Gitlab
  module Ci
    module Build
      module Prerequisite
        # Holds the first job of a top-level group until its runner (jobs as pods of k3s) is ready, making it on first
        # use. A runner which is not ready in time drops the job with :unmet_prerequisites and a message in its log;
        # retrying the job resumes the (idempotent) provisioning.
        class GroupRunner < Base
          WAIT_SECONDS = 300
          POLL_SECONDS = 5

          def unmet?
            return false unless group && enabled?

            !ready?
          end

          def complete!
            return unless unmet?

            record = ::Namespaces::CiRunner.for_group!(group)
            record.update!(status: :pending) if record.status_failed?
            wait_until_ready(record)
          end

          private

          def enabled?
            ::Gitlab::GroupRunner.enabled? && platform_project && build.project_id != platform_project.id
          end

          # Projects of a user namespace have no group: they keep the runners of the instance
          def group
            root = build.project.root_ancestor
            root if root.is_a?(::Group)
          end

          def platform_project
            ::Gitlab::EnvironmentAgent::Cluster.platform_project
          end

          def ready?
            ::Namespaces::CiRunner.status_ready.exists?(namespace_id: group.id)
          end

          def wait_until_ready(record)
            deadline = Time.current + WAIT_SECONDS
            loop do
              result = ::Namespaces::CiRunners::ProvisionService.new(record).execute
              return if result.state == :ready

              if Time.current >= deadline
                message = "The runner of the group #{group.full_path} is not ready: #{record.reload.last_error || 'its ' \
                  'manager has not called GitLab yet'}. Retry the job, or ask an administrator to look at the namespace " \
                  "#{record.kube_namespace} in k3s."
                build.trace.set("#{message}\n")
                raise message
              end

              sleep POLL_SECONDS
              record.reload
            end
          end
        end
      end
    end
  end
end
