# frozen_string_literal: true

class Groups::AppTemplatesController < Groups::ApplicationController
  before_action :authorize_app_template!

  feature_category :groups_and_projects

  def create
    result = Projects::AppTemplates::CreateService.new(group: group, current_user: current_user,
      params: params.permit(:name).to_h.symbolize_keys).execute

    if result.error?
      flash[:alert] = result.message
      return redirect_to new_project_path(namespace_id: group.id, anchor: 'create_app_template')
    end

    redirect_to project_path(result.payload[:project])
  end

  private

  def authorize_app_template!
    render_404 unless Projects::AppTemplates::CreateService.allowed?(group, current_user)
  end
end
