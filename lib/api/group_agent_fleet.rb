# frozen_string_literal: true

module API
  class GroupAgentFleet < ::API::Base
    before { authenticate! }

    feature_category :groups_and_projects
    urgency :low

    class Entity < Grape::Entity
      expose :status, :provider, :last_error
      expose(:group_id) { |fleet| fleet.namespace_id }
      expose(:projects) do |fleet|
        ::Namespaces::AgentFleet::PROJECTS.keys.filter_map { |name| fleet.public_send(name)&.full_path }
      end
    end

    params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the group' }
    resource :groups, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS do
      desc 'Get the agents fleet of a group' do
        success Entity
        failure [{ code: 404, message: 'Not found' }]
      end
      get ':id/agent_fleet' do
        fleet = user_group.agent_fleet
        not_found!('Agents fleet') unless fleet

        present fleet, with: Entity
      end

      desc 'Create an agents fleet in a group' do
        success Entity
        failure [{ code: 400, message: 'Bad request' }, { code: 403, message: 'Forbidden' }]
      end
      params do
        optional :provider, type: String, default: 'anthropic', desc: 'The provider of the model'
        optional :token, type: String, desc: 'A Claude token, made with claude setup-token'
        optional :subgroup, type: String, desc: 'The path of a subgroup to create the fleet in'
      end
      post ':id/agent_fleet' do
        result = ::Namespaces::AgentFleets::CreateService.new(group: user_group, current_user: current_user,
          params: declared_params).execute

        forbidden! if result.reason == :forbidden
        render_api_error!(result.message, 400) if result.error?

        present result.payload[:fleet], with: Entity
      end
    end
  end
end
