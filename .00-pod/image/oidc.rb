# frozen_string_literal: true

# GitLab as the identity provider of Kubernetes: creates the OAuth application once and hands it to
# Headlamp in a Secret, which k3s applies from its manifests directory, and the groups of the Kubernetes
# administrators (with root in it) and of the readers
require 'json'

# not headlamp.json: k3s names its addons after the file, and headlamp.yaml exists
path = '/pod/oidc/gitlab-oidc.json'
return unless File.directory?(File.dirname(path))

domain = ENV.fetch('DOMAIN', '')
admin_group = ENV.fetch('K8S_ADMIN_GROUP', 'k8s-admins')
viewer_group = ENV.fetch('K8S_VIEWER_GROUP', 'k8s-viewers')
data = {}

# the groups exist with or without a domain, so that members are ready for when Kubernetes accepts them
begin
  root = User.find_by!(username: 'root')
  [admin_group, viewer_group].each do |name|
    group = Group.find_by_full_path(name) ||
      Groups::CreateService.new(root, name: name, path: name,
        organization_id: Organizations::Organization.first.id).execute
    raise "group #{name}: #{group.errors.full_messages.to_sentence}" if group.errors.any?

    group.add_member(root, Gitlab::Access::OWNER) unless group.owners.include?(root)
  end
rescue StandardError => e
  # GitLab starts after this script: a failure here must not keep it down
  warn "oidc: groups #{admin_group}, #{viewer_group} not ready: #{e.message}"
end

unless domain.empty?
  app = Authn::OauthApplication.find_by(uid: 'kubernetes') ||
    Authn::OauthApplication.new(uid: 'kubernetes', name: 'Kubernetes', trusted: true, confidential: true,
      organization: Organizations::Organization.first)
  app.redirect_uri = "https://headlamp.#{domain}/oidc-callback\nhttp://localhost:8000"
  app.scopes = 'openid profile email'

  previous = File.exist?(path) ? JSON.parse(File.read(path)).dig('stringData', 'HEADLAMP_CONFIG_OIDC_CLIENT_SECRET') : nil
  app.renew_secret if previous.nil? || app.new_record?
  app.save!

  data = {
    HEADLAMP_CONFIG_OIDC_CLIENT_ID: app.uid,
    HEADLAMP_CONFIG_OIDC_CLIENT_SECRET: app.plaintext_secret || previous,
    HEADLAMP_CONFIG_OIDC_IDP_ISSUER_URL: "https://gitlab.#{domain}",
    HEADLAMP_CONFIG_OIDC_SCOPES: 'profile,email'
  }
end

# written without a domain too, as Headlamp waits for this Secret
secret = { apiVersion: 'v1', kind: 'Secret', metadata: { name: 'headlamp-oidc', namespace: 'kube-system' },
           stringData: data }
File.write(path, JSON.generate(secret), perm: 0o600)
puts "oidc: #{domain.empty? ? 'no domain, off' : "application kubernetes ready for headlamp.#{domain}"}"
