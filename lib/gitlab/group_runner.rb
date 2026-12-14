# frozen_string_literal: true

module Gitlab
  # The runner of a top-level group: its jobs are pods of k3s, in a namespace of the group, without the Docker socket
  # of the host. The manager of the runner and the namespace are made by a pipeline of the platform project, like the
  # agent of an environment. The settings come from the environment of the stack (docker-compose.yml.example).
  module GroupRunner
    NAMESPACE_PREFIX = 'ci-g'
    MANAGER_PREFIX = 'runner-g'
    DEFAULT_CONCURRENCY = 2
    DEFAULT_PODS = 6
    DEFAULT_CPU = '2'
    DEFAULT_MEMORY = '4Gi'
    CONNECTION_TIMEOUT = 10.minutes
    POLL_INTERVAL = 15.seconds

    class << self
      # Off by default: the old runner of the stack is still there, and the jobs which build images need the Docker
      # socket until they are moved to BuildKit (.00-pod/plan-ci-runners.md).
      def enabled?
        ENV['CI_GROUP_RUNNERS'] != 'false'
      end

      # Kubernetes namespace of the job pods of one group. The id keeps it stable when the group is renamed.
      def namespace(group_id)
        "#{NAMESPACE_PREFIX}#{Integer(group_id)}"
      end

      def manager_name(group_id)
        "#{MANAGER_PREFIX}#{Integer(group_id)}"
      end

      # Jobs of the group at the same time: beyond it they wait in GitLab, where it can be seen
      def concurrency
        positive_integer('CI_RUNNER_CONCURRENCY', DEFAULT_CONCURRENCY)
      end

      def quota_pods
        positive_integer('CI_QUOTA_PODS', DEFAULT_PODS)
      end

      def quota_cpu
        ENV['CI_QUOTA_CPU'].presence || DEFAULT_CPU
      end

      def quota_memory
        ENV['CI_QUOTA_MEMORY'].presence || DEFAULT_MEMORY
      end

      def image
        "gitlab/gitlab-runner:#{ENV['RUNNER_VERSION'].presence || 'latest'}"
      end

      def pipeline_variables(action:, group_id:, token: nil)
        vars = { GROUP_RUNNER_ACTION: action, GROUP_RUNNER_GROUP: Integer(group_id).to_s }
        return vars unless action == 'apply'

        vars.merge(
          GROUP_RUNNER_TOKEN: token,
          GROUP_RUNNER_CONCURRENCY: concurrency.to_s,
          GROUP_RUNNER_QUOTA_PODS: quota_pods.to_s,
          GROUP_RUNNER_QUOTA_CPU: quota_cpu,
          GROUP_RUNNER_QUOTA_MEMORY: quota_memory,
          GROUP_RUNNER_IMAGE: image)
      end

      private

      def positive_integer(name, default)
        value = Integer(ENV[name].to_s, exception: false)
        value && value > 0 ? value : default
      end
    end
  end
end
