#!/usr/bin/env bash
# Publishes the compiled frontend as an image named after the hash of its sources, unless it exists already, and
# prints the reference of the image. The compilation is the longest part of the build and almost no change of ours
# touches it: build.sh then takes the result with FRONTEND_IMAGE, and a change of Ruby builds in a few minutes.
#
#   FRONTEND_IMAGE=$(IMAGE_PREFIX=ghcr.io/owner/repo ./.00-pod/frontend.sh) ./.00-pod/build.sh
#   IMAGE_PREFIX      where the image goes: <IMAGE_PREFIX>/frontend:<hash>
#   ./frontend.sh --name  prints the reference without building anything
#   FRONTEND_SALT     any value: changes the hash, so that the frontend is compiled again
#
# The hash covers the files the frontend is compiled from (list below). A file the frontend needs that is not in the
# list does not compile it again when it changes: add it, or change FRONTEND_SALT.
set -euo pipefail
cd "$(dirname "$0")/.."

prefix=${IMAGE_PREFIX:?IMAGE_PREFIX is required}

sources=(
  package.json yarn.lock .npmrc patches
  babel.config.js postcss.config.js .browserslistrc
  app/assets app/graphql locale vendor/assets scripts/frontend
  'config/*.js' 'config/*.mjs' 'config/*.json' config/helpers config/plugins config/vue3migration config/rspack
  .00-pod/build/Dockerfile
)

hash=$({ git ls-files -s -- "${sources[@]}"; echo "gems=${BUILD_GEMS:-0} salt=${FRONTEND_SALT:-}"; } | sha256sum | cut -c1-16)
image="$prefix/frontend:$hash"

if [ "${1:-}" = "--name" ]; then
  echo "$image"
  exit 0
fi

if docker manifest inspect "$image" > /dev/null 2>&1; then
  echo "frontend: $image exists, not compiled again" >&2
else
  echo "frontend: compiling $image" >&2
  docker buildx build --push -f .00-pod/build/Dockerfile --build-arg BUILD_GEMS="${BUILD_GEMS:-0}" \
    --target frontend-dist -t "$image" . >&2
fi
echo "$image"
