# syntax=docker/dockerfile:1
# GitLab built from the sources of this repository, on the Cloud Native images of the same release:
# they bring the system packages, Ruby and the gems. The build context is the root of the repository.
#
# Targets: webservice, sidekiq, toolbox, workhorse
ARG GITLAB_VERSION=v19.7.0
ARG CNG=registry.gitlab.com/gitlab-org/build/cng
ARG NODE_VERSION=22.23.1
ARG GO_VERSION=1.25.10
# Off by default, each one makes the build much longer. 1 to turn on
#   BUILD_STYLES  compile the stylesheets (SCSS, Tailwind) again, in webservice and workhorse
#   BUILD_GEMS    install the gems of Gemfile.lock, in webservice, sidekiq and toolbox
ARG BUILD_STYLES=0
ARG BUILD_GEMS=0
# Where webservice and workhorse take the compiled frontend: by default the build of this Dockerfile (the stage
# frontend-dist). The workflow builds that stage on its own, only when the frontend sources changed, publishes it
# and gives its reference here: a change of Ruby then does not compile the frontend again.
ARG FRONTEND_IMAGE=frontend-dist

FROM scratch AS sources
COPY app /app
COPY config /config
COPY db /db
COPY lib /lib
COPY gems /gems
COPY data /data
COPY locale /locale
COPY VERSION /VERSION

FROM ${CNG}/gitlab-webservice-ce:${GITLAB_VERSION} AS rails-base

FROM rails-base AS gems-0
# The gems come from the image: stop if Gemfile.lock changed
COPY Gemfile.lock /tmp/Gemfile.lock
RUN cmp /tmp/Gemfile.lock /srv/gitlab/Gemfile.lock \
 || { echo "Gemfile.lock differs from the one of the image: build with BUILD_GEMS=1" >&2; exit 1; }

FROM rails-base AS gems-1
USER root
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential cmake pkg-config git libpq-dev libicu-dev \
    libre2-dev libssl-dev libyaml-dev libffi-dev zlib1g-dev libxml2-dev libxslt1-dev \
 && rm -rf /var/lib/apt/lists/*
COPY Gemfile Gemfile.lock /srv/gitlab/
COPY gems /srv/gitlab/gems
COPY vendor/gems /srv/gitlab/vendor/gems
WORKDIR /srv/gitlab
# the image installs with BUNDLE_DEPLOYMENT, which refuses a Gemfile.lock that changed
RUN BUNDLE_DEPLOYMENT=false BUNDLE_FROZEN=true bundle install --jobs 4 \
 && chown -R git:git /srv/gitlab/vendor/bundle

# What the images of the other components take from the gems stage: nothing when it is off
FROM scratch AS bundle-0
FROM scratch AS bundle-1
COPY --from=gems-1 /srv/gitlab/vendor/bundle /srv/gitlab/vendor/bundle
COPY Gemfile Gemfile.lock /srv/gitlab/
FROM bundle-${BUILD_GEMS} AS bundle
FROM gems-${BUILD_GEMS} AS rails-check

FROM node:${NODE_VERSION}-bookworm-slim AS node

FROM rails-check AS assets
USER root
COPY --from=node /usr/local /opt/node
ENV PATH=/opt/node/bin:$PATH NODE_ENV=production RAILS_ENV=production \
    NODE_OPTIONS=--max-old-space-size=8192 NO_SOURCEMAPS=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential python3 git \
 && rm -rf /var/lib/apt/lists/*
# our own files are left out: changing them does not compile the frontend again
COPY --exclude=.00-pod --exclude=.github --exclude=docker-compose.yml . /srv/gitlab/
WORKDIR /srv/gitlab
# yarn and yarnpkg are links to the Yarn 1 of the node image, which is not copied
RUN rm -f /opt/node/bin/yarn /opt/node/bin/yarnpkg \
 && corepack enable \
 && yarn install --immutable \
 && bin/rake gettext:compile \
 && rm -rf public/assets/webpack \
 && yarn rspack-prod \
 && mv public/assets/webpack /webpack

# The compiled frontend alone: this is what the workflow publishes as ghcr.io/<repo>/frontend:<hash of the sources>
FROM scratch AS frontend-dist
COPY --from=assets /webpack /webpack

FROM assets AS styles-compile
# the same configuration examples as the CNG images take to compile
RUN cp config/gitlab.yml.example config/gitlab.yml \
 && cp config/database.yml.postgresql config/database.yml \
 && bin/rake gitlab:assets:compile

FROM scratch AS styles-0
FROM scratch AS styles-1
COPY --from=styles-compile /srv/gitlab/public/assets /srv/gitlab/public/assets
FROM styles-${BUILD_STYLES} AS styles

FROM ${FRONTEND_IMAGE} AS frontend

FROM ${CNG}/gitlab-webservice-ce:${GITLAB_VERSION} AS webservice
COPY --from=bundle --chown=git:git / /
COPY --from=sources --chown=git:git / /srv/gitlab/
COPY --from=styles --chown=git:git / /
USER root
RUN rm -rf /srv/gitlab/public/assets/webpack
COPY --from=frontend --chown=git:git /webpack /srv/gitlab/public/assets/webpack
USER git

FROM debian:bookworm-slim AS secrets-tools
ADD --checksum=sha256:e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b \
    https://github.com/getsops/sops/releases/download/v3.13.3/sops-v3.13.3.linux.amd64 /tools/sops
ADD --checksum=sha256:63d2f666efd5456eff86c956449ecb322f2b6eb6c5a5af4714ebb318650867cd \
    https://github.com/FiloSottile/age/releases/download/v1.4.0/age-v1.4.0-linux-amd64.tar.gz /tmp/age.tar.gz
RUN tar -xzf /tmp/age.tar.gz -C /tmp && cp /tmp/age/age-keygen /tools/ && chmod 755 /tools/*

FROM ${CNG}/gitlab-sidekiq-ce:${GITLAB_VERSION} AS sidekiq
COPY --from=bundle --chown=git:git / /
COPY --from=sources --chown=git:git / /srv/gitlab/
COPY --from=secrets-tools /tools/ /usr/local/bin/

FROM ${CNG}/gitlab-toolbox-ce:${GITLAB_VERSION} AS toolbox
# first start of the compose file: configuration, instance settings, runners
COPY --chmod=0755 .00-pod/image /pod/bin
COPY --from=bundle --chown=git:git / /
COPY --from=sources --chown=git:git / /srv/gitlab/

FROM golang:${GO_VERSION}-bookworm AS workhorse-build
COPY workhorse /workhorse
WORKDIR /workhorse
RUN make

FROM ${CNG}/gitlab-workhorse-ce:${GITLAB_VERSION} AS workhorse
COPY --from=styles --chown=git:git / /
USER root
COPY --from=workhorse-build /workhorse/gitlab-workhorse /workhorse/gitlab-zip-cat \
     /workhorse/gitlab-zip-metadata /workhorse/gitlab-resize-image /usr/local/bin/
RUN rm -rf /srv/gitlab/public/assets/webpack
COPY --from=frontend --chown=git:git /webpack /srv/gitlab/public/assets/webpack
USER git
