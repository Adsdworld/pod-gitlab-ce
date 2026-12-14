#!/usr/bin/env bash
# Builds the GitLab images from the sources of the repository. Needs Docker with buildx, and about
# 12 GB of free memory for the frontend.
#
#   ./build.sh [component...]      components: webservice sidekiq toolbox workhorse
#   IMAGE_PREFIX and IMAGE_TAG name the images: pod-gitlab/<component>:dev by default
#   BUILD_STYLES=1 compiles the stylesheets, BUILD_GEMS=1 installs a changed Gemfile.lock
#   CACHE_REF=ghcr.io/<owner>/<repo>/buildcache keeps the layers in a registry between builds (needs a buildx
#   builder of the docker-container driver, and a login when the registry asks for one)
set -euo pipefail
cd "$(dirname "$0")/.."

prefix=${IMAGE_PREFIX:-pod-gitlab}
tag=${IMAGE_TAG:-dev}
[ $# -gt 0 ] || set -- webservice sidekiq toolbox workhorse

cache=()
if [ -n "${CACHE_REF:-}" ]; then
  cache=(--cache-from "type=registry,ref=$CACHE_REF" --cache-to "type=registry,ref=$CACHE_REF,mode=max,ignore-error=true")
fi

# The stages the components share (the frontend above all) are built once: the cache of the builder holds them
for component in "$@"; do
  docker buildx build --load -f .00-pod/build/Dockerfile --build-arg BUILD_STYLES="${BUILD_STYLES:-0}" --build-arg BUILD_GEMS="${BUILD_GEMS:-0}" \
    "${cache[@]}" --target "$component" -t "$prefix/$component:$tag" .
done
