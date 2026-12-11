# frozen_string_literal: true

module Projects
  class UpstreamsController < Projects::ApplicationController
    before_action :authorize_admin_project!
    before_action :authorize_upstreams!

    feature_category :source_code_management
    urgency :low

    def create
      upstream = ProjectUpstream.new(project: project, repository: params[:repository].to_s.strip)

      if upstream.save
        Projects::Upstreams::SyncWorker.perform_async(project.id)
        done(notice: format(_('%{repository} is now an upstream of this project.'), repository: upstream.repository))
      else
        done(alert: upstream.errors.full_messages.to_sentence)
      end
    end

    def destroy
      ProjectUpstream.find_by!(project_id: project.id, id: params[:id]).destroy!
      done(notice: _('The upstream was removed. Nothing was deleted on GitHub.'))
    end

    def sync
      Projects::Upstreams::SyncWorker.perform_async(project.id)
      done(notice: _('Synchronization started.'))
    end

    private

    def authorize_upstreams!
      access_denied! unless Gitlab::Upstreams::Access.use?(current_user, project.namespace)
    end

    def done(flash_options)
      redirect_to project_settings_repository_path(project, anchor: 'js-upstreams'), **flash_options
    end
  end
end
