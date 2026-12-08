# syntax=docker/dockerfile:1
# GitLab built from the sources of this repository, on the Cloud Native images of the same release:
# they bring the system packages, Ruby and the gems. The build context is the root of the repository.
#
# Targets: webservice, sidekiq, toolbox, workhorse
ARG GITLAB_VERSION=v19.6.2
ARG CNG=registry.gitlab.com/gitlab-org/build/cng
ARG NODE_VERSION=22.23.1
ARG GO_VERSION=1.25.10

FROM scratch AS sources
COPY app /app
COPY config /config
COPY db /db
COPY lib /lib
COPY gems /gems
COPY data /data
COPY locale /locale
COPY VERSION /VERSION

FROM ${CNG}/gitlab-webservice-ce:${GITLAB_VERSION} AS rails-check
# The gems come from the image: a change of Gemfile.lock needs another build, stop here
COPY Gemfile.lock /tmp/Gemfile.lock
RUN cmp /tmp/Gemfile.lock /srv/gitlab/Gemfile.lock \
 || { echo "Gemfile.lock differs from the one of the image: not supported yet" >&2; exit 1; }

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

FROM ${CNG}/gitlab-webservice-ce:${GITLAB_VERSION} AS webservice
COPY --from=sources --chown=git:git / /srv/gitlab/
USER root
RUN rm -rf /srv/gitlab/public/assets/webpack
COPY --from=assets --chown=git:git /webpack /srv/gitlab/public/assets/webpack
USER git

FROM ${CNG}/gitlab-sidekiq-ce:${GITLAB_VERSION} AS sidekiq
COPY --from=sources --chown=git:git / /srv/gitlab/

FROM ${CNG}/gitlab-toolbox-ce:${GITLAB_VERSION} AS toolbox
# first start of the compose file: configuration, instance settings, runners
COPY --chmod=0755 .00-pod/image /pod/bin
COPY --from=sources --chown=git:git / /srv/gitlab/

FROM golang:${GO_VERSION}-bookworm AS workhorse-build
COPY workhorse /workhorse
WORKDIR /workhorse
RUN make

FROM ${CNG}/gitlab-workhorse-ce:${GITLAB_VERSION} AS workhorse
USER root
COPY --from=workhorse-build /workhorse/gitlab-workhorse /workhorse/gitlab-zip-cat \
     /workhorse/gitlab-zip-metadata /workhorse/gitlab-resize-image /usr/local/bin/
RUN rm -rf /srv/gitlab/public/assets/webpack
COPY --from=assets --chown=git:git /webpack /srv/gitlab/public/assets/webpack
USER git
