# frozen_string_literal: true

module API
  class ProjectUpstreams < ::API::Base
    before { authenticate! }

    feature_category :source_code_management
    urgency :low

    helpers do
      def authorize_upstreams!
        forbidden! unless ::Gitlab::Upstreams::Access.use?(current_user, user_project.namespace)
      end

      def authorize_app_registration!(namespace)
        forbidden! unless ::Gitlab::Upstreams::Access.register?(current_user, namespace)
      end

      def app_summary(app)
        { configured: app.present?, namespace_id: app&.namespace_id, app_id: app&.app_id }
      end
    end

    class Entity < Grape::Entity
      expose :id, :repository, :enabled, :last_synced_at, :last_error
    end

    resource :projects, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS do
      desc 'List the GitHub upstreams of a project'
      params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project' }
      get ':id/upstreams' do
        authorize_upstreams!
        present ProjectUpstream.where(project_id: user_project.id).order(:id), with: Entity
      end

      desc 'Add a GitHub upstream to a project'
      params do
        requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project'
        requires :repository, type: String, desc: 'GitHub repository, as owner/name'
      end
      post ':id/upstreams' do
        authorize_upstreams!
        upstream = ProjectUpstream.new(project: user_project, repository: params[:repository].strip)
        render_validation_error!(upstream) unless upstream.save

        ::Projects::Upstreams::SyncWorker.perform_async(user_project.id)
        status :created
        present upstream, with: Entity
      end

      desc 'Synchronize the upstreams of a project now'
      params { requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project' }
      post ':id/upstreams/sync' do
        authorize_upstreams!
        ::Projects::Upstreams::SyncWorker.perform_async(user_project.id)
        status :accepted
      end

      desc 'Remove a GitHub upstream from a project'
      params do
        requires :id, types: [String, Integer], desc: 'The ID or URL-encoded path of the project'
        requires :upstream_id, type: Integer, desc: 'The ID of the upstream'
      end
      delete ':id/upstreams/:upstream_id' do
        authorize_upstreams!
        upstream = ProjectUpstream.find_by!(project_id: user_project.id, id: params[:upstream_id])
        upstream.destroy!
        status :no_content
      end
    end

    resource :namespaces, requirements: ::API::NAMESPACE_OR_PROJECT_REQUIREMENTS do
      desc 'Show the GitHub App registered for a namespace'
      params { requires :id, types: [String, Integer], desc: 'The ID or path of the namespace' }
      get ':id/github_sync_app' do
        namespace = find_namespace!(params[:id])
        authorize_app_registration!(namespace)
        app_summary(GithubSyncApp.find_by(namespace_id: namespace.id))
      end

      desc 'Register or replace the GitHub App of a namespace'
      params do
        requires :id, types: [String, Integer], desc: 'The ID or path of the namespace'
        requires :app_id, type: Integer, desc: 'ID of the GitHub App'
        requires :private_key, type: String, desc: 'Private key of the GitHub App, in PEM format'
        requires :webhook_secret, type: String, desc: 'Secret of the webhook of the GitHub App'
      end
      put ':id/github_sync_app' do
        namespace = find_namespace!(params[:id])
        authorize_app_registration!(namespace)

        app = GithubSyncApp.find_by(namespace_id: namespace.id) ||
          GithubSyncApp.find_by(app_id: params[:app_id], namespace_id: nil) || GithubSyncApp.new
        app.assign_attributes(declared(params, include_missing: false).except(:id))
        app.namespace = namespace
        app.created_by ||= current_user
        render_validation_error!(app) unless app.save

        app_summary(app)
      end

      desc 'Remove the GitHub App of a namespace'
      params { requires :id, types: [String, Integer], desc: 'The ID or path of the namespace' }
      delete ':id/github_sync_app' do
        namespace = find_namespace!(params[:id])
        authorize_app_registration!(namespace)
        app = GithubSyncApp.find_by!(namespace_id: namespace.id)
        app.destroy!
        status :no_content
      end

      desc 'List the GitHub repositories the App of a namespace can access'
      params { requires :id, types: [String, Integer], desc: 'The ID or path of the namespace' }
      get ':id/github_sync_app/repositories' do
        namespace = find_namespace!(params[:id])
        forbidden! unless ::Gitlab::Upstreams::Access.use?(current_user, namespace)
        ::Gitlab::Upstreams::GithubApp.for_namespace(namespace).repositories
      rescue ::Gitlab::Upstreams::GithubApp::Error => e
        render_api_error!(e.message, 502)
      end
    end
  end
end
