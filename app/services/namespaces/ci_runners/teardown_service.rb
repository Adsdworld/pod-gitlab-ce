# frozen_string_literal: true

module Namespaces
  module CiRunners
    # Removes the namespace and the manager of the runner of a group, with a pipeline of the platform project. The names
    # come from the id of the group, so it works when the group, and its rows, are already gone.
    class TeardownService
      def initialize(group_id:)
        @group_id = Integer(group_id)
      end

      def execute
        platform = ::Gitlab::EnvironmentAgent::Cluster.platform_project
        return unless platform

        user = ::Gitlab::EnvironmentAgent::Cluster.service_user(platform)
        variables = ::Gitlab::GroupRunner.pipeline_variables(action: 'delete', group_id: @group_id)
        ::Gitlab::Auth::CurrentUserMode.bypass_session!(user.id) do
          result = ::Ci::CreatePipelineService.new(platform, user, ref: platform.default_branch_or_main,
            variables_attributes: variables.map { |key, value| { key: key.to_s, value: value } })
            .execute(:api, ignore_skip_ci: true)
          raise "platform: #{result.message}" if result.error?
        end
      end
    end
  end
end
