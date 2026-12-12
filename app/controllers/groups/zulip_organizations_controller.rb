# frozen_string_literal: true

class Groups::ZulipOrganizationsController < Groups::ApplicationController
  before_action :authorize_admin_group!
  before_action :require_top_level_group!

  feature_category :groups_and_projects

  def show
    Gitlab::PollingInterval.set_header(response, interval: 2_000) if group.zulip_organization&.status_pending?

    render partial: 'groups/zulip'
  end

  def create
    result = Namespaces::ZulipOrganizations::CreateService.new(group: group, current_user: current_user).execute

    flash[:alert] = result.message if result.error?
    redirect_to group_path(group)
  end

  def update
    result = Namespaces::ZulipOrganizations::LinkService.new(group: group, current_user: current_user,
      params: { url: params.require(:zulip_organization)[:url] }).execute

    flash[:alert] = result.message if result.error?
    redirect_to group_path(group)
  end

  def destroy
    Namespaces::ZulipOrganizations::UnlinkService.new(group: group, current_user: current_user).execute

    redirect_to group_path(group), status: :see_other
  end

  private

  def require_top_level_group!
    render_404 unless group.root?
  end
end
