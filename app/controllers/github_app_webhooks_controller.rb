# frozen_string_literal: true

class GithubAppWebhooksController < ApplicationController
  respond_to :json

  skip_before_action :authenticate_user!
  skip_before_action :verify_authenticity_token

  before_action :authenticate_signature!

  feature_category :source_code_management

  urgency :high

  def create
    return head :ok if request.headers['X-GitHub-Event'] == 'ping'

    payload = Gitlab::Json.parse(request.raw_post)
    return head :bad_request unless payload.is_a?(Hash) && payload['repository'].is_a?(Hash)

    repository = payload['repository']['full_name'].to_s.downcase
    ids = ProjectUpstream.enabled.where('lower(repository) = ?', repository).distinct.pluck(:project_id)
    Project.id_in(ids).each do |project|
      Projects::Upstreams::SyncWorker.perform_async(project.id) if GithubSyncApp.for_project(project)&.id == @app.id
    end

    head :accepted
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def authenticate_signature!
    @app = GithubSyncApp.find_by(app_id: request.headers['X-GitHub-Hook-Installation-Target-ID'].to_s.to_i)
    secret = @app&.webhook_secret
    return head :unauthorized if secret.blank?

    expected = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, request.raw_post)}"
    given = request.headers['X-Hub-Signature-256'].to_s
    head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(expected, given)
  end
end
