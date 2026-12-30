# frozen_string_literal: true

# GitLab as the identity provider of Kubernetes: creates the OAuth application once and hands it to
# Headlamp in a Secret, which k3s applies from its manifests directory, and the groups of the Kubernetes
# administrators (with root in it) and of the readers
require 'json'

# not headlamp.json: k3s names its addons after the file, and headlamp.yaml exists
path = '/pod/oidc/gitlab-oidc.json'
return unless File.directory?(File.dirname(path))

domain = ENV.fetch('DOMAIN')
# the applications and Headlamp, on another server perhaps
k8s_domain = ENV['K8S_DOMAIN'].to_s.empty? ? domain : ENV['K8S_DOMAIN']
admin_group = ENV.fetch('K8S_ADMIN_GROUP', 'k8s-admins')
viewer_group = ENV.fetch('K8S_VIEWER_GROUP', 'k8s-viewers')

begin
  root = User.find_by!(username: 'root')
  [admin_group, viewer_group].each do |name|
    group = Group.find_by_full_path(name) ||
      Groups::CreateService.new(root, name: name, path: name,
        visibility_level: Gitlab::VisibilityLevel::INTERNAL,
        organization_id: Organizations::Organization.first.id).execute[:group]
    raise "group #{name}: #{group.errors.full_messages.to_sentence}" if group.errors.any?

    group.add_member(root, Gitlab::Access::OWNER) unless group.owners.include?(root)
  end
rescue StandardError => e
  # GitLab starts after this script: a failure here must not keep it down
  warn "oidc: groups #{admin_group}, #{viewer_group} not ready: #{e.message}"
end

app = Authn::OauthApplication.find_by(uid: 'kubernetes') ||
  Authn::OauthApplication.new(uid: 'kubernetes', name: 'Kubernetes', trusted: true, confidential: true,
    organization: Organizations::Organization.first)
app.redirect_uri = "https://headlamp.#{k8s_domain}/oidc-callback\nhttp://localhost:8000"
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

secret = { apiVersion: 'v1', kind: 'Secret', metadata: { name: 'headlamp-oidc', namespace: 'kube-system' },
           stringData: data }
File.write(path, JSON.generate(secret), perm: 0o600)
puts "oidc: application kubernetes ready for headlamp.#{k8s_domain}"

# one application for each repository of FLUX_REPOS which asks for it with ?oidc=<path>, handed to its namespace by
# the service flux of the compose file
slug = ->(value) { value.downcase.gsub(/[^a-z0-9-]/, '-') }
ENV.fetch('FLUX_REPOS', '').split(/[,\s]+/).each do |entry|
  address, query = entry.split('?', 2)
  callback = query.to_s.split('&').find { |part| part.start_with?('oidc=/') }&.delete_prefix('oidc=')
  next unless callback

  begin
    owner, name = address.sub(%r{\A[a-z]+://}, '').sub(%r{//.*}, '').sub(%r{/+\z}, '').sub(/\.git\z/, '')
      .split(%r{[/:]}).last(2)
    namespace = slug.call("#{owner}-#{name}")[0, 63].sub(/-+\z/, '')
    host = "#{slug.call(name).sub(/-+\z/, '')}.#{owner.downcase}.apps.k3s.#{k8s_domain}"

    client = Authn::OauthApplication.find_by(uid: namespace) ||
      Authn::OauthApplication.new(uid: namespace, name: namespace, trusted: true, confidential: true,
        organization: Organizations::Organization.first)
    client.redirect_uri = "https://#{host}#{callback}"
    client.scopes = 'openid profile email'

    file = "/pod/oidc/#{namespace}.client"
    known = File.exist?(file) ? JSON.parse(File.read(file)).dig('stringData', 'client_secret') : nil
    client.renew_secret if known.nil? || client.new_record?
    client.save!

    File.write(file, JSON.generate(apiVersion: 'v1', kind: 'Secret',
      metadata: { name: 'stack-oidc', namespace: namespace },
      stringData: { client_id: client.uid, client_secret: client.plaintext_secret || known,
                    issuer: "https://gitlab.#{domain}" }), perm: 0o600)
    puts "oidc: application #{namespace} ready for #{host}"
  rescue StandardError => e
    warn "oidc: #{entry}: #{e.message}"
  end
end

# the repository of FLUX_REPOS with ?groups=<service>:<port>&provision=<path> creates the organizations of the groups:
# GitLab reads where and with which secret in shared/pod/zulip.json, the same secret goes to its namespace
ENV.fetch('FLUX_REPOS', '').split(/[,\s]+/).each do |entry|
  address, query = entry.split('?', 2)
  options = query.to_s.split('&').filter_map { |part| part.split('=', 2) if part.include?('=') }.to_h
  next unless options['provision']&.start_with?('/') && options['groups']

  begin
    owner, name = address.sub(%r{\A[a-z]+://}, '').sub(%r{//.*}, '').sub(%r{/+\z}, '').sub(/\.git\z/, '')
      .split(%r{[/:]}).last(2)
    namespace = slug.call("#{owner}-#{name}")[0, 63].sub(/-+\z/, '')
    host = "#{slug.call(name).sub(/-+\z/, '')}.#{owner.downcase}.apps.k3s.#{k8s_domain}"
    service = options['groups'].split(':').first

    file = "/pod/oidc/#{namespace}.provision"
    secret = File.exist?(file) ? JSON.parse(File.read(file)).dig('stringData', 'secret') : SecureRandom.hex(32)
    File.write(file, JSON.generate(apiVersion: 'v1', kind: 'Secret',
      metadata: { name: 'stack-provision', namespace: namespace }, stringData: { secret: secret }), perm: 0o600)

    FileUtils.mkdir_p('/srv/gitlab/shared/pod')
    File.write('/srv/gitlab/shared/pod/zulip.json', JSON.generate(
      host_pattern: "#{service}.{}.apps.k3s.#{k8s_domain}",
      api_url: "https://#{host}#{options['provision']}",
      secret: secret), perm: 0o600)
    puts "zulip: organizations are created on #{host}"
  rescue StandardError => e
    warn "zulip: #{entry}: #{e.message}"
  end
end
