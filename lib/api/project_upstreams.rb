# frozen_string_literal: true

module API
  class ProjectUpstreams < ::API::Base
    before { authenticate! }
    before { authenticated_as_admin! }

    feature_category :source_code_management
    urgency :low

    class Entity < Grape::Entity
      expose :id, :repository, :enabled, :last_synced_at, :last_error
    end

    resource :projects, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS do
      desc 'List the GitHub upstreams of a project'
      params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project' }
      get ':id/upstreams' do
        present ProjectUpstream.where(project_id: user_project.id).order(:id), with: Entity
      end

      desc 'Add a GitHub upstream to a project'
      params do
        requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project'
        requires :repository, type: String, desc: 'GitHub repository, as owner/name'
      end
      post ':id/upstreams' do
        upstream = ProjectUpstream.new(project: user_project, repository: params[:repository].strip)
        render_validation_error!(upstream) unless upstream.save

        ::Projects::Upstreams::SyncWorker.perform_async(user_project.id)
        status :created
        present upstream, with: Entity
      end

      desc 'Synchronize the upstreams of a project now'
      params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project' }
      post ':id/upstreams/sync' do
        ::Projects::Upstreams::SyncWorker.perform_async(user_project.id)
        status :accepted
      end

      desc 'Remove a GitHub upstream from a project'
      params do
        requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project'
        requires :upstream_id, type: Integer, desc: 'The ID of the upstream'
      end
      delete ':id/upstreams/:upstream_id' do
        upstream = ProjectUpstream.find_by!(project_id: user_project.id, id: params[:upstream_id])
        upstream.destroy!
        status :no_content
      end
    end

    resource :github_sync_app do
      desc 'Show whether the GitHub App is registered'
      get do
        app = GithubSyncApp.first
        { configured: app.present?, app_id: app&.app_id }
      end

      desc 'Register or replace the GitHub App'
      params do
        requires :app_id, type: Integer, desc: 'ID of the GitHub App'
        requires :private_key, type: String, desc: 'Private key of the GitHub App, in PEM format'
        requires :webhook_secret, type: String, desc: 'Secret of the webhook of the GitHub App'
      end
      put do
        app = GithubSyncApp.first || GithubSyncApp.new
        render_validation_error!(app) unless app.update(declared(params, include_missing: false))
        { configured: true, app_id: app.app_id }
      end

      desc 'List the GitHub repositories the App can access'
      get :repositories do
        Gitlab::Upstreams::GithubApp.new.repositories
      rescue Gitlab::Upstreams::GithubApp::Error => e
        render_api_error!(e.message, 502)
      end
    end
  end
end
