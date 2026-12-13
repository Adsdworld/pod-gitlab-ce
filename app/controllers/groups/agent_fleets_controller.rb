# frozen_string_literal: true

class Groups::AgentFleetsController < Groups::ApplicationController
  before_action :authorize_agent_fleet!

  feature_category :groups_and_projects

  def show
    @fleet = group.agent_fleet
    return render_404 unless @fleet

    return unless params[:partial]

    Gitlab::PollingInterval.set_header(response, interval: 2_000) if @fleet.status_pending?
    render partial: 'groups/agent_fleets/status', locals: { fleet: @fleet }
  end

  def create
    result = Namespaces::AgentFleets::CreateService.new(group: group, current_user: current_user,
      params: fleet_params).execute

    if result.error?
      flash[:alert] = result.message
      return redirect_to new_project_path(namespace_id: group.id, anchor: 'create_agents_fleet')
    end

    redirect_to group_agent_fleet_path(result.payload[:fleet].namespace)
  end

  private

  def authorize_agent_fleet!
    render_404 unless Namespaces::AgentFleets::CreateService.allowed?(group, current_user)
  end

  def fleet_params
    permitted = params.permit(:provider, :token, :subgroup, :in_subgroup)
    permitted[:subgroup] = nil unless Gitlab::Utils.to_boolean(permitted.delete(:in_subgroup))
    permitted.to_h.symbolize_keys
  end
end
