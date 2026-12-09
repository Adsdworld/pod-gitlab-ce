# pod-gitlab-ce

GitLab CE 19.6.2 as separate containers with Docker Compose, in place of the Omnibus image. This branch
holds the GitLab sources (to change them) and the compose file at the root (to run
them), with its scripts in `.00-pod/`. PostgreSQL and Redis are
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
| `registry` | container registry |
| `runner` | CI jobs: runners `container` and `bash`, registered at the first start |
| `setup`, `migrations`, `registry-migrations` | run once at each start |

## Start, on any server

`docker-compose.yml` is the only file needed (Docker Compose 2.23 or later). It needs a domain, and
everything is in HTTPS on port 443, through Caddy: `gitlab.$DOMAIN`, `registry.$DOMAIN`,
`headlamp.$DOMAIN` and `*.apps.$DOMAIN`. Nothing listens in HTTP.

```bash
export DOMAIN=example.com
docker compose up -d      # the first start loads the database, count several minutes
docker compose exec webservice cat /srv/gitlab/config/initial_root_password
```

Sign in as `root`. Keep `DOMAIN` set for every `docker compose` command. `GITLAB_TAG` chooses the version of the images.

By default the certificates are signed by Caddy itself: browsers warn, and Docker clients need the
registry in the `insecure-registries` of their daemon. The authority is the volume file
`ca.crt` of Caddy (`docker compose cp caddy:/data/ca.crt .`). With `LOCAL_CERTS=` (set, empty), Caddy asks Let's Encrypt instead,
for a domain that points to the server. The names have to resolve to the server, in DNS or in the
`hosts` file of the clients.

Secrets are generated in the `config` volume: back it up with the data volumes.

The runner has the Docker socket of the host: its jobs can take control of the machine.

## Kubernetes

The stack also runs three k3s servers (embedded etcd), Traefik for the applications,
Headlamp, and Caddy in front. Each application declares `<name>.apps.$DOMAIN` in its `Ingress`.

| Variable | Effect |
|---|---|
| `DOMAIN` | required: `gitlab.`, `registry.`, `headlamp.` and `*.apps.` under it |
| `LOCAL_CERTS` | certificates signed by Caddy, by default. Set it empty for Let's Encrypt |
| `K8S_SUBNET_PREFIX` | network of the stack, `172.30.99` by default: one for each stack of a server |

The Kubernetes API listens on the server only, ports 6443 to 6445.

```bash
docker compose exec k3s-1 kubectl get nodes
docker compose exec k3s-1 kubectl -n kube-system create token headlamp-admin   # full rights
```

The accounts of GitLab sign in to Kubernetes: on `headlamp.$DOMAIN`, and on the API with their OpenID token. The members of the GitLab group
`k8s-admins` (`K8S_ADMIN_GROUP`) have all rights, those of `k8s-viewers` (`K8S_VIEWER_GROUP`) can read everything but
the secrets. Both groups are created at the first start with `root` in them. The others have none until a role binds
`gitlab:<username>` or `gitlab:<group>`.

Update one server at a time (`K3S_1_VERSION`, `K3S_2_VERSION`, `K3S_3_VERSION`), one minor version
at most, and keep the variables afterwards:

```bash
docker compose exec k3s-1 kubectl drain k3s-2 --ignore-daemonsets --delete-emptydir-data
K3S_2_VERSION=v1.34.2-k3s1 docker compose up -d --wait --no-deps k3s-2
docker compose exec k3s-1 kubectl uncordon k3s-2
```

The k3s containers are privileged, and `up` raises `fs.inotify.max_user_instances` on the host.

## Build from the sources

```bash
./.00-pod/build.sh                 # from the root of the repository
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
