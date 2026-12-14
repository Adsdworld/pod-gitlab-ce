#!/usr/bin/env bash
# Builds the GitLab images from the sources of the repository. Needs Docker with buildx, and about
# 12 GB of free memory for the frontend.
#
#   ./build.sh [component...]      components: webservice sidekiq toolbox workhorse
#   IMAGE_PREFIX and IMAGE_TAG name the images: pod-gitlab/<component>:dev by default
#   BUILD_STYLES=1 compiles the stylesheets, BUILD_GEMS=1 installs a changed Gemfile.lock
#   PUSH=1 sends the images to the registry from the build, instead of loading them in the local Docker
#   FRONTEND_IMAGE takes the compiled frontend from an image (see frontend.sh) instead of compiling it here
set -euo pipefail
cd "$(dirname "$0")/.."

prefix=${IMAGE_PREFIX:-pod-gitlab}
tag=${IMAGE_TAG:-dev}
[ $# -gt 0 ] || set -- webservice sidekiq toolbox workhorse

output=--load
[ -z "${PUSH:-}" ] || output=--push
frontend=()
[ -z "${FRONTEND_IMAGE:-}" ] || frontend=(--build-arg "FRONTEND_IMAGE=$FRONTEND_IMAGE")

for component in "$@"; do
  docker buildx build "$output" -f .00-pod/build/Dockerfile --build-arg BUILD_STYLES="${BUILD_STYLES:-0}" --build-arg BUILD_GEMS="${BUILD_GEMS:-0}" \
    "${frontend[@]}" --target "$component" -t "$prefix/$component:$tag" .
done
