#!/bin/bash
set -euo pipefail
cd /srv/pod-gitlab-ce
. ./.env
host=gitlab.$DOMAIN
api=https://$host/api/v4
config=sync-config
dc() { docker compose --env-file .env -f src/docker-compose.yml -f sync/compose.yml "$@"; }
token=

call() {
  curl -fsS --resolve "$host:443:127.0.0.1" -H @<(printf 'PRIVATE-TOKEN: %s' "$token") "$@"
}

first_id() {
  grep -o '"id":[0-9]*' | head -n1 | cut -d: -f2
}

echo "waiting for GitLab"
until [ "$(curl -s -o /dev/null -m 10 -w '%{http_code}' --resolve "$host:443:127.0.0.1" "https://$host/users/sign_in")" = 200 ]; do sleep 5; done

token=$(cat $config/gitlab.token 2>/dev/null || true)
if [ -z "$token" ] || ! call "$api/user" >/dev/null 2>&1; then
  echo "creating the GitLab token of the relay"
  token=$(docker exec -w /srv/gitlab pod-gitlab-webservice-1 bin/rails runner "u = User.find_by_username!('root'); a = { name: 'sync', scopes: %w[api write_repository], expires_at: 360.days.from_now }; a[:organization] = u.organization if PersonalAccessToken.column_names.include?('organization_id'); puts u.personal_access_tokens.create!(a).token" 2>/dev/null | tail -n1)
  (umask 077 && printf '%s' "$token" > $config/gitlab.token)
fi

call "$api/hooks" | grep -q 'http://sync:8000/gitlab' ||
  printf '%s' "$(cat $config/webhook.secret)" |
  call -X POST "$api/hooks" -d url=http://sync:8000/gitlab -d push_events=true -d tag_push_events=true -d enable_ssl_verification=false --data-urlencode token@- >/dev/null

while read -r -u3 project upstream _; do
  [ -n "${upstream:-}" ] || continue
  group=${project%/*}
  name=${project##*/}
  group_id=$(call "$api/groups/${group//\//%2F}" 2>/dev/null | first_id || true)
  [ -n "$group_id" ] || group_id=$(call -X POST "$api/groups" -d "name=$group" -d "path=$group" | first_id)
  encoded=${project//\//%2F}
  id=$(call "$api/projects/$encoded" 2>/dev/null | first_id || true)
  [ -n "$id" ] || id=$(call -X POST "$api/projects" -d "name=$name" -d "path=$name" -d "namespace_id=$group_id" | first_id)
  if call "$api/projects/$id/protected_branches/main" >/dev/null 2>&1; then
    call -X PATCH "$api/projects/$id/protected_branches/main" -d allow_force_push=true >/dev/null
  else
    call -X POST "$api/projects/$id/protected_branches" -d name=main -d allow_force_push=true >/dev/null
  fi
  for mirror in $(call "$api/projects/$id/remote_mirrors" | grep -o '"id":[0-9]*' | cut -d: -f2); do
    call -X DELETE "$api/projects/$id/remote_mirrors/$mirror" >/dev/null
  done
  echo "$project <-> $upstream"
done 3< $config/links

dc up -d --build sync >/dev/null
dc restart sync >/dev/null
sleep 15
dc logs --since 20s sync
