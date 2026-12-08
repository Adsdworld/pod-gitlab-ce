#!/usr/bin/env bash
# Builds the GitLab images from the sources of the repository. Needs Docker with buildx, and about
# 12 GB of free memory for the frontend.
#
#   ./build.sh [component...]      components: webservice sidekiq toolbox workhorse
#   IMAGE_PREFIX and IMAGE_TAG name the images: pod-gitlab/<component>:dev by default
set -euo pipefail
cd "$(dirname "$0")/.."

prefix=${IMAGE_PREFIX:-pod-gitlab}
tag=${IMAGE_TAG:-dev}
[ $# -gt 0 ] || set -- webservice sidekiq toolbox workhorse

for component in "$@"; do
  docker buildx build --load -f .00-pod/build/Dockerfile --target "$component" -t "$prefix/$component:$tag" .
done
