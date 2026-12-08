# pod-gitlab-ce

GitLab CE 19.6.2 as separate containers with Docker Compose, in place of the Omnibus image. This branch
holds the GitLab sources (to change them) and the compose file at the root (to run
them), with its scripts in `pod/`. PostgreSQL and Redis are
the official images. The GitLab components run
GitLab's Cloud Native images, or the ones built from these sources.

Branches: `upstream/19.6` is the release as published, `custom/19.6` is the release plus our changes.

Telemetry is off: service ping, version check, product usage data, Snowplow, Sentry and Gravatar.

This is a setup for a lab: plain HTTP, no Git over SSH, no backups, no object storage.

| Service | Role |
|---|---|
| `postgres`, `redis` | databases |
| `gitaly` | Git repositories |
| `webservice`, `workhorse` | web interface and API |
| `sidekiq` | background jobs |
| `registry` | container registry, only with `COMPOSE_PROFILES=registry` |
| `runner` | CI jobs: runners `container` and `bash`, registered at the first start |
| `setup`, `migrations`, `registry-migrations` | run once at each start |

## Start, on any server

`docker-compose.yml` is the only file needed (Docker Compose 2.23 or later).

```bash
export GITLAB_HOST=192.168.1.10
docker compose up -d      # the first start loads the database, count several minutes
docker compose exec webservice cat /srv/gitlab/config/initial_root_password
```

Sign in as `root`. Keep the variables set for every `docker compose` command. `GITLAB_TAG` chooses the version of the images, `HTTP_PORT` the web
port, and `COMPOSE_PROFILES=registry` adds the container registry. Docker clients then need it in
the `insecure-registries` of their daemon, as it is plain HTTP.

Secrets are generated in the `config` volume: back it up with the data volumes.

The runner has the Docker socket of the host: its jobs can take control of the machine.

## Build from the sources

```bash
./pod/build.sh                 # from the root of the repository
```

Then `GITLAB_IMAGES=pod-gitlab GITLAB_TAG=dev docker compose up -d`.

| Change | Taken by the build |
|---|---|
| Ruby (`app`, `lib`, `config`, `db`, `gems`), translations | yes |
| Frontend JavaScript and Vue | yes |
| Workhorse (`workhorse/`) | yes |
| Stylesheets (SCSS, Tailwind) | not yet |
| `Gemfile.lock` | not yet, the build stops |
| Gitaly, registry, GitLab Shell | no, their sources are other repositories |

## Images built by GitHub

The workflow `.github/workflows/images.yml` builds each push on `custom/**` and each `v*` tag, and
publishes `ghcr.io/adsdworld/pod-gitlab-ce/<component>`, tagged with the commit and with the branch
or tag name (`custom-19.6`). The packages must be public, or the server signed in to ghcr.io.
