# frozen_string_literal: true

module Namespaces
  module CiRunners
    # Makes the runner of a top-level group in GitLab, and asks the platform pipeline for its namespace and its manager
    # in k3s. Idempotent: every step checks what exists.
    #
    # pending/failed -> (runner, platform pipeline) -> provisioning
    # provisioning   -> ready once the manager has called GitLab, otherwise Result#waiting
    class ProvisionService
      Error = Class.new(StandardError)
      Result = Struct.new(:state, keyword_init: true) # :ready or :waiting

      def initialize(record)
        @record = record
      end

      def execute
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) { run }
      end

      private

      attr_reader :record

      def run
        raise Error, 'The platform project does not exist' unless platform

        record.with_lock do
          next await_connection if record.status_provisioning?

          deploy(ensure_runner)
          record.update!(status: :provisioning, last_error: nil)
          Result.new(state: :waiting)
        end
      end

      def group
        record.namespace
      end

      def platform
        @platform ||= ::Gitlab::EnvironmentAgent::Cluster.platform_project
      end

      def user
        @user ||= ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
      end

      # The manager called GitLab after the pipeline was made: it is running with the token of this runner.
      def await_connection
        runner = record.runner
        if runner&.contacted_at && runner.contacted_at > record.updated_at
          record.update!(status: :ready, last_error: nil)
          return Result.new(state: :ready)
        end

        # the manager never came: go back to pending, so that the next run deploys it again
        if record.updated_at < ::Gitlab::GroupRunner::CONNECTION_TIMEOUT.ago
          record.update!(status: :pending, last_error: 'The runner did not call GitLab in time')
        end

        Result.new(state: :waiting)
      end

      def ensure_runner
        runner = record.runner
        return runner if runner

        result = ::Ci::Runners::CreateRunnerService.new(user: user, params: {
          runner_type: 'group_type', scope: group, description: "k3s #{group.full_path}",
          run_untagged: true, tag_list: ['container']
        }).execute
        raise Error, "The runner of #{group.full_path} was not created: #{Array(result.errors).join(', ')}" if result.error?

        runner = result.payload[:runner]
        record.update!(runner_id: runner.id)
        runner
      end

      def deploy(runner)
        variables = ::Gitlab::GroupRunner.pipeline_variables(action: 'apply', group_id: group.id, token: runner.token)
        result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
          variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
          .execute(:api, ignore_skip_ci: true)
        raise Error, "platform: #{result.message}" if result.error?
      end
    end
  end
end
