#!/usr/bin/env bash
# Generates, once, the secrets and the configuration of every component, from .env
set -euo pipefail
cd "$(dirname "$0")"
[ -f .env ] || { echo "copy .env.example to .env and edit it first" >&2; exit 1; }
[ -e config/secrets.yml ] && { echo "config/ already generated"; exit 0; }
set -a; . ./.env; set +a
rnd() { openssl rand -hex "${1:-32}"; }
db_password=$(rnd 16)
gitaly_token=$(rnd)
mkdir -p config
chmod 700 config

echo "POSTGRES_PASSWORD=$db_password" >> .env
chmod 600 .env
printf '%s' "$(rnd 12)" > config/initial_root_password
printf '%s' "$(rnd)" > config/shell_secret
openssl rand -base64 32 | tr -d '\n' > config/workhorse_secret
openssl req -x509 -newkey rsa:4096 -nodes -days 3650 -subj /CN=gitlab-issuer \
  -keyout config/registry.key -out config/registry.crt 2>/dev/null

cat > config/secrets.yml <<Y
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

database() {
  printf '  %s:\n    adapter: postgresql\n    encoding: unicode\n    database: gitlabhq_production\n' "$1"
  printf '    username: git\n    password: "%s"\n    host: postgres\n' "$db_password"
}
{ echo 'production:'; database main; database ci; echo '    database_tasks: false'; } > config/database.yml
printf 'production:\n  url: redis://redis:6379\n' > config/resque.yml
printf 'production:\n  adapter: redis\n  url: redis://redis:6379\n' > config/cable.yml
printf '[redis]\nURL = "redis://redis:6379"\n' > config/workhorse-config.toml

cat > config/gitlab.yml <<Y
production: &base
  gitlab:
    usage_ping_enabled: false
    host: $GITLAB_HOST
    port: $HTTP_PORT
    https: false
    ssh_host: $GITLAB_HOST
  gitaly:
    token: $gitaly_token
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
Y

if [[ ,${COMPOSE_PROFILES:-}, == *,registry,* ]]; then
  cat >> config/gitlab.yml <<Y
  registry:
    enabled: true
    host: $GITLAB_HOST
    port: $REGISTRY_PORT
    api_url: http://registry:5000
    key: /srv/gitlab/config/registry.key
    issuer: gitlab-issuer
Y
fi

cat > config/gitaly.toml <<Y
bin_dir = "/usr/local/bin"
listen_addr = "0.0.0.0:8075"
[auth]
token = "$gitaly_token"
[[storage]]
name = "default"
path = "/home/git/repositories"
[gitlab]
url = "http://workhorse:8181"
secret_file = "/config/shell_secret"
[logging]
format = "json"
dir = "/var/log/gitaly"
Y

cat > config/registry.yml <<Y
version: 0.1
http:
  addr: :5000
  secret: $(rnd)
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
    realm: http://$GITLAB_HOST:$HTTP_PORT/jwt/auth
    service: container_registry
    issuer: gitlab-issuer
    rootcertbundle: /config/registry.crt
Y
# The containers run with other users, config/ itself stays closed on the host
chmod 644 config/*
echo "done. Root password: config/initial_root_password"
