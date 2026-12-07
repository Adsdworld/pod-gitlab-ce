#!/usr/bin/env bash
# Registers the two instance runners: "container" (Docker executor) and "bash" (shell executor)
set -euo pipefail
cd "$(dirname "$0")"
set -a; . ./.env; set +a
url="http://$GITLAB_HOST:$HTTP_PORT"

register() { # tag executor [options]
  local tag=$1 executor=$2
  shift 2
  if docker compose exec -T runner grep -qs "name = \"$tag\"" /etc/gitlab-runner/config.toml; then
    echo "runner $tag already registered"
    return
  fi
  local token
  token=$(docker compose exec -T -e TAG="$tag" webservice /srv/gitlab/bin/rails runner '
    params = { runner_type: "instance_type", description: ENV["TAG"], tag_list: [ENV["TAG"]], run_untagged: false }
    result = Ci::Runners::CreateRunnerService.new(user: User.find_by_username!("root"), params: params).execute
    abort result.errors.join(", ") if result.error?
    puts result.payload[:runner].token' | tail -1)
  docker compose exec -T runner gitlab-runner register --non-interactive \
    --url "$url" --token "$token" --name "$tag" --executor "$executor" "$@"
}

# the socket lets the jobs build the images of pod/gitlab-ci.yml
register container docker --docker-image alpine:3 --docker-volumes /var/run/docker.sock:/var/run/docker.sock
register bash shell
