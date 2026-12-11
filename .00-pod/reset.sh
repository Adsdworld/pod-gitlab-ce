#!/bin/sh
set -eu

main() {
  src=$(cd "$(dirname "$0")/.." && pwd)
  root=${STACK_DIR:-$(dirname "$src")}
  snapshot=$root/snapshot.tar
  if [ "${1-}" = --fresh ]; then
    rm -f "$snapshot"
    shift
  fi
  if [ -z "${NO_PULL-}" ]; then
    git -C "$src" pull --ff-only
    dc pull --ignore-buildable
  fi
  project=$(dc config | sed -n 's/^name: //p')
  : "${project:?}"
  dc down -t 1 --remove-orphans
  docker volume ls -q -f "label=com.docker.compose.project=$project" |
    grep -vx "${project}_caddydata" | xargs -r docker volume rm

  restored=
  if [ -s "$snapshot" ]; then
    dc up --no-start
    archive "tar -xpf /snapshot/snapshot.tar -C /volumes"
    restored=1
  fi

  dc up -d migrations registry-migrations
  wait_for migrations

  if [ -z "$restored" ] || ! docker logs "$(dc ps -aq migrations)" 2>/dev/null | grep -q '^pod-state: unchanged'; then
    wait_for registry-migrations
    dc stop postgres gitaly
    archive "umask 077 && tar -cpf /snapshot/snapshot.tar.tmp -C /volumes . && mv /snapshot/snapshot.tar.tmp /snapshot/snapshot.tar"
  fi

  dc up -d "$@"
}

dc() {
  docker compose --env-file "$root/.env" -f "$src/docker-compose.yml" ${EXTRA_COMPOSE:+-f "$EXTRA_COMPOSE"} "$@"
}

wait_for() {
  container=$(dc ps -aq "$1")
  if [ "$(docker wait "$container")" != 0 ]; then
    docker logs --tail 50 "$container"
    exit 1
  fi
}

archive() {
  script=$1
  set --
  for volume in config runnerconfig oidc pgdata repositories uploads shared registrydata; do
    set -- "$@" -v "${project}_$volume:/volumes/$volume"
  done
  image=$(docker inspect -f '{{.Config.Image}}' "$(dc ps -aq postgres)")
  docker run --rm --network none "$@" -v "$root:/snapshot" --entrypoint /bin/sh "$image" -c "$script"
}

main "$@"
exit
