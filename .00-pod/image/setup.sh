#!/usr/bin/env bash
# First service of the compose file. Secrets are generated once and kept in the config volume, the
# configuration files are written again at each start from them and from the environment.
set -euo pipefail
dir=/pod/config
cd "$dir"
# behind Caddy, in HTTPS
: "${DOMAIN:?set DOMAIN}"
host=gitlab.$DOMAIN http_port=443 https=true url=https://gitlab.$DOMAIN
registry_host=registry.$DOMAIN registry_port=443

rnd() { openssl rand -hex "${1:-32}"; }
secret() { # file command...
  local file=$1
  shift
  [ -s "$file" ] || printf '%s' "$("$@")" > "$file"
}

secret db_password rnd 16
secret gitaly_token rnd
secret registry_http_secret rnd
secret initial_root_password rnd 12
secret shell_secret rnd
secret workhorse_secret openssl rand -base64 32
secret kas_secret openssl rand -base64 32
secret kas_private_secret openssl rand -base64 32
secret kas_websocket_secret openssl rand -base64 72
[ -s registry.key ] || openssl req -x509 -newkey rsa:4096 -nodes -days 3650 -subj /CN=gitlab-issuer \
  -keyout registry.key -out registry.crt 2>/dev/null

[ -s secrets.yml ] || cat > secrets.yml <<Y
production:
  secret_key_base: $(rnd 64)
  otp_key_base: $(rnd 64)
  db_key_base: $(rnd 64)
  encrypted_settings_key_base: $(rnd 64)
  active_record_encryption_primary_key: ["$(rnd 16)"]
  active_record_encryption_deterministic_key: ["$(rnd 16)"]
  active_record_encryption_key_derivation_salt: "$(rnd 16)"
  openid_connect_signing_key: |
$(openssl genrsa 2048 2>/dev/null | sed 's/^/    /')
Y

db_password=$(cat db_password)
database() {
  printf '  %s:\n    adapter: postgresql\n    encoding: unicode\n    database: gitlabhq_production\n' "$1"
  printf '    username: git\n    password: "%s"\n    host: postgres\n' "$db_password"
}
{ echo 'production:'; database main; database ci; echo '    database_tasks: false'; } > database.yml
printf 'production:\n  url: redis://redis:6379\n' > resque.yml
printf 'production:\n  adapter: redis\n  url: redis://redis:6379\n' > cable.yml
printf '[redis]\nURL = "redis://redis:6379"\n' > workhorse-config.toml
if [ -n "${LFS_S3_ENDPOINT:-}" ]; then
  : "${LFS_S3_ACCESS_KEY:?set LFS_S3_ACCESS_KEY}" "${LFS_S3_SECRET_KEY:?set LFS_S3_SECRET_KEY}"
  cat >> workhorse-config.toml <<Y
[object_storage]
provider = "AWS"
[object_storage.s3]
aws_access_key_id = "$LFS_S3_ACCESS_KEY"
aws_secret_access_key = "$LFS_S3_SECRET_KEY"
Y
fi

cat > gitlab.yml <<Y
production: &base
  gitlab:
    usage_ping_enabled: false
    host: $host
    port: $http_port
    https: $https
    ssh_host: $host
  gitaly:
    token: $(cat gitaly_token)
  repositories:
    storages:
      default:
        gitaly_address: tcp://gitaly:8075
  gitlab_shell:
    secret_file: /srv/gitlab/config/shell_secret
  workhorse:
    secret_file: /srv/gitlab/config/workhorse_secret
  monitoring:
    ip_whitelist: [127.0.0.0/8, 172.16.0.0/12]
  gitlab_kas:
    enabled: true
    secret_file: /pod/config/kas_secret
    external_url: wss://$host/-/kubernetes-agent/
    internal_url: grpc://kas:8153
    external_k8s_proxy_url: $url/-/kubernetes-agent/k8s-proxy/
Y
cat >> gitlab.yml <<Y
  registry:
    enabled: true
    host: $registry_host
    port: $registry_port
    api_url: http://registry:5000
    key: /srv/gitlab/config/registry.key
    issuer: gitlab-issuer
Y
# The files of Git LFS on another server, in an S3 storage. Everything else stays in the volumes. Through GitLab by
# default; with LFS_S3_DIRECT_DOWNLOAD the clients download from the endpoint itself, which they must reach
if [ -n "${LFS_S3_ENDPOINT:-}" ]; then
  proxy_download=true
  [ -z "${LFS_S3_DIRECT_DOWNLOAD:-}" ] || proxy_download=false
  cat >> gitlab.yml <<Y
  object_store:
    enabled: true
    proxy_download: $proxy_download
    connection:
      provider: AWS
      endpoint: "$LFS_S3_ENDPOINT"
      path_style: true
      region: "$LFS_S3_REGION"
      aws_access_key_id: "$LFS_S3_ACCESS_KEY"
      aws_secret_access_key: "$LFS_S3_SECRET_KEY"
      # the storage puts the parts of a big file together in one request: 100 s for 1.7 GB on slow disks, over the 60 s of Excon
      connection_options: {read_timeout: 600}
    objects:
      lfs: {bucket: "$LFS_S3_BUCKET"}
Y
  for type in artifacts external_diffs uploads packages dependency_proxy terraform_state pages ci_secure_files \
    agent_plan_content ci_catalog_bundles duo_session_capsules; do
    echo "      $type: {enabled: false}" >> gitlab.yml
  done
fi

cat > kas.yaml <<Y
gitlab:
  address: http://workhorse:8181
  authentication_secret_file: /pod/config/kas_secret
agent:
  listen: {network: tcp, address: "0.0.0.0:8150", websocket: true}
  kubernetes_api:
    listen: {network: tcp, address: "0.0.0.0:8154"}
    url_path_prefix: /k8s-proxy/
    websocket_token_secret_file: /pod/config/kas_websocket_secret
api:
  listen: {network: tcp, address: "0.0.0.0:8153", authentication_secret_file: /pod/config/kas_secret}
private_api:
  listen: {network: tcp, address: "0.0.0.0:8155", authentication_secret_file: /pod/config/kas_private_secret}
redis:
  server: {address: redis:6379}
Y

cat > gitaly.toml <<Y
bin_dir = "/usr/local/bin"
listen_addr = "0.0.0.0:8075"
[auth]
token = "$(cat gitaly_token)"
[[storage]]
name = "default"
path = "/home/git/repositories"
[gitlab]
url = "http://workhorse:8181"
secret_file = "/pod/config/shell_secret"
[logging]
format = "json"
dir = "/var/log/gitaly"
Y

cat > registry.yml <<Y
version: 0.1
http:
  addr: :5000
  secret: $(cat registry_http_secret)
storage:
  filesystem:
    rootdirectory: /var/lib/registry
  delete:
    enabled: true
database:
  enabled: true
  host: postgres
  port: 5432
  user: git
  password: $db_password
  dbname: registry
  sslmode: disable
auth:
  token:
    realm: $url/jwt/auth
    service: container_registry
    issuer: gitlab-issuer
    rootcertbundle: /pod/config/registry.crt
Y

# Read by containers with other users, the volume is only reachable through Docker
chmod 644 ./*
# git writes the runner configuration and the registry data
chown 1000:1000 /pod/registry /pod/oidc /pod/apphosts
