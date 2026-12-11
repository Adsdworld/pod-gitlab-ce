# frozen_string_literal: true

class GithubAppsController < ApplicationController
  API = 'https://api.github.com'
  PURPOSE = :github_app_manifest

  before_action :authenticate_user!

  feature_category :source_code_management
  urgency :low

  def show
    @namespace = namespace_from_params
    authorize_registration!(@namespace)

    @namespaces = manageable_namespaces
    @apps = GithubSyncApp.where(namespace_id: @namespaces.map(&:id)).index_by(&:namespace_id)
    @app = @apps[@namespace.id] || GithubSyncApp.find_by(namespace_id: @namespace.id)
    return load_details if @app

    @owner = params[:owner].to_s.strip[/\A[A-Za-z0-9-]+\z/]
    @app_name = params[:name].presence || default_name(@namespace)
    @form_url = form_url(@owner, state_for(@namespace))
    @manifest = manifest(@namespace, @app_name).to_json
  end

  def destroy
    namespace = namespace_from_params
    authorize_registration!(namespace)

    GithubSyncApp.find_by!(namespace_id: namespace.id).destroy!
    redirect_to github_app_path(namespace_id: namespace.id), notice: _('The GitHub App was removed from GitLab.')
  end

  def callback
    data = verifier.verified(params[:state], purpose: PURPOSE)
    return access_denied! unless data && data['user_id'] == current_user.id

    namespace = Namespace.find(data['namespace_id'])
    authorize_registration!(namespace)

    app = convert(params[:code].to_s, namespace)
    return redirect_to github_app_path(namespace_id: namespace.id), alert: app if app.is_a?(String)

    redirect_to github_app_path(namespace_id: namespace.id),
      notice: _('The GitHub App was created. Install it on your repositories to finish.')
  end

  private

  def namespace_from_params
    Namespace.find_by_id(params[:namespace_id]) || current_user.namespace
  end

  def authorize_registration!(namespace)
    access_denied! unless Gitlab::Upstreams::Access.register?(current_user, namespace)
  end

  def manageable_namespaces
    groups = current_user.can_admin_all_resources? ? Group.where(parent_id: nil) : current_user.owned_groups
    [current_user.namespace, *groups.order(:path).to_a].uniq
  end

  def load_details
    github = Gitlab::Upstreams::GithubApp.new(@app)
    @info = github.info
    @install_url = "#{@info['html_url']}/installations/new"
    @settings_url = settings_url(@info)
    @repositories = github.repositories
  rescue Gitlab::Upstreams::GithubApp::Error => e
    @github_error = e.message
  end

  def settings_url(info)
    owner = info['owner'] || {}
    base = owner['type'] == 'Organization' ? "https://github.com/organizations/#{owner['login']}" : 'https://github.com'
    "#{base}/settings/apps/#{info['slug']}"
  end

  def verifier
    Rails.application.message_verifier(PURPOSE)
  end

  def state_for(namespace)
    verifier.generate({ namespace_id: namespace.id, user_id: current_user.id }, expires_in: 30.minutes,
      purpose: PURPOSE)
  end

  def default_name(namespace)
    "gitlab-sync-#{namespace.full_path.tr('/', '-')}".truncate(34, omission: '')
  end

  def form_url(owner, state)
    base = owner ? "https://github.com/organizations/#{owner}/settings/apps/new" : 'https://github.com/settings/apps/new'
    "#{base}?state=#{CGI.escape(state)}"
  end

  def manifest(_namespace, name)
    base = Gitlab.config.gitlab.url.chomp('/')

    {
      name: name,
      url: base,
      hook_attributes: { url: "#{base}/-/github_app/webhook", active: true },
      redirect_url: "#{base}/-/github_app/callback",
      public: false,
      default_permissions: { contents: 'write', metadata: 'read', workflows: 'write' },
      default_events: ['push']
    }
  end

  def convert(code, namespace)
    return _('GitHub did not send a code. Start again.') if code.blank?

    response = Gitlab::HTTP.post("#{API}/app-manifests/#{ERB::Util.url_encode(code)}/conversions",
      headers: { 'Accept' => 'application/vnd.github+json', 'User-Agent' => 'gitlab-upstreams' })
    return format(_('GitHub refused to create the App (%{code}).'), code: response.code) unless response.success?

    body = Gitlab::Json.parse(response.body)
    app = GithubSyncApp.new(namespace: namespace, created_by: current_user, app_id: body['id'],
      private_key: body['pem'], webhook_secret: body['webhook_secret'])
    app.save ? app : app.errors.full_messages.to_sentence
  end
end
