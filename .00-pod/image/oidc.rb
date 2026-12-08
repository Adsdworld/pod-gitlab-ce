# frozen_string_literal: true

# GitLab as the identity provider of Kubernetes: creates the OAuth application once and hands it to
# Headlamp in a Secret, which k3s applies from its manifests directory
require 'json'

# not headlamp.json: k3s names its addons after the file, and headlamp.yaml exists
path = '/pod/oidc/gitlab-oidc.json'
return unless File.directory?(File.dirname(path))

domain = ENV.fetch('DOMAIN', '')
data = {}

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
