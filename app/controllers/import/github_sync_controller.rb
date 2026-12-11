# frozen_string_literal: true

module Import
  class GithubSyncController < ApplicationController
    before_action :authenticate_user!
    before_action :load_namespace

    feature_category :importers
    urgency :low

    def new; end

    def create
      @repository_input = params[:repository].to_s
      repository = Gitlab::Upstreams::Repository.parse(@repository_input)
      return fail_with(_('Enter a GitHub repository as owner/name or as its URL.')) unless repository

      sync = params[:sync] == '1'
      token = installation_token(repository)
      return unless token

      project = create_project(repository, sync ? nil : token)
      return fail_with(project.errors.full_messages.to_sentence) unless project.persisted?

      if sync
        ProjectUpstream.create!(project: project, repository: repository)
        Projects::Upstreams::SyncWorker.perform_async(project.id)
      end

      redirect_to project_path(project), notice: success_message(repository, sync)
    end

    private

    def load_namespace
      @namespace = Namespace.find_by_id(params[:namespace_id]) || current_user.namespace
      access_denied! unless can?(current_user, :create_projects, @namespace)
      access_denied! unless Gitlab::Upstreams::Access.use?(current_user, @namespace)

      @app = GithubSyncApp.for_namespace(@namespace)
    end

    def installation_token(repository)
      unless @app
        fail_with(_('No GitHub App is registered for this namespace.'))
        return
      end

      Gitlab::Upstreams::GithubApp.new(@app).token_for(repository)
    rescue Gitlab::Upstreams::GithubApp::Error => e
      @install_url = install_url
      fail_with(format(_('GitHub does not give GitLab access to %{repository}: %{error}'), repository: repository, error: e.message))
      nil
    end

    def install_url
      Gitlab::Upstreams::GithubApp.new(@app).installation_url
    rescue StandardError
      nil
    end

    def create_project(repository, import_token)
      name = repository.split('/').last
      attributes = {
        name: name,
        path: name,
        namespace_id: @namespace.id,
        visibility_level: Gitlab::VisibilityLevel::PRIVATE,
        initialize_with_readme: false
      }
      attributes[:import_url] = "https://x-access-token:#{import_token}@github.com/#{repository}.git" if import_token

      ::Projects::CreateService.new(current_user, attributes).execute
    end

    def success_message(repository, sync)
      if sync
        format(_('The first synchronization with %{repository} has started. The repository fills in within a few seconds, then stays synchronized.'), repository: repository)
      else
        format(_('The import of %{repository} has started. It is not synchronized with GitHub afterwards.'), repository: repository)
      end
    end

    def fail_with(message)
      flash.now[:alert] = message
      render :new, status: :unprocessable_entity
    end
  end
end
