# pod-gitlab-ce

GitLab CE 19.6.2 as separate containers with Docker Compose, in place of the Omnibus image. This branch
holds the GitLab sources (to change them) and this directory (to run them). PostgreSQL and Redis are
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
| `runner` | CI jobs: runners `container` and `bash` |
| `migrations`, `registry-migrations`, `registry-volume` | run once at each start |

## Start

```bash
cd pod
cp .env.example .env      # set GITLAB_HOST
./setup.sh                # secrets and configuration, in config/
docker compose up -d      # the first start loads the database, count several minutes
```

Sign in as `root` with the password of `config/initial_root_password`.

Docker clients need the registry in the `insecure-registries` of their daemon, as it is plain HTTP.

## Build from the sources

```bash
./pod/build.sh                 # from the root of the repository
```

Then set in `pod/.env` the images to use, and `docker compose up -d`:

```
WEBSERVICE_IMAGE=pod-gitlab/webservice:dev
SIDEKIQ_IMAGE=pod-gitlab/sidekiq:dev
TOOLBOX_IMAGE=pod-gitlab/toolbox:dev
WORKHORSE_IMAGE=pod-gitlab/workhorse:dev
```

| Change | Taken by the build |
|---|---|
| Ruby (`app`, `lib`, `config`, `db`, `gems`), translations | yes |
| Frontend JavaScript and Vue | yes |
| Workhorse (`workhorse/`) | yes |
| Stylesheets (SCSS, Tailwind) | not yet |
| `Gemfile.lock` | not yet, the build stops |
| Gitaly, registry, GitLab Shell | no, their sources are other repositories |

## Runners

```bash
./register-runners.sh
```

The runner has the Docker socket of the host: its jobs can take control of the machine.
