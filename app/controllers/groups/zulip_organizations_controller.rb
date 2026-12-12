# frozen_string_literal: true

class Groups::ZulipOrganizationsController < Groups::ApplicationController
  before_action :authorize_admin_group!
  before_action :require_top_level_group!

  feature_category :groups_and_projects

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
