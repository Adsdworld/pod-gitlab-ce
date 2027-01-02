# pod-gitlab-ce

A place to host ideas: **Git, sign-in and CI from GitLab, deployment on Kubernetes**, in one
Docker Compose file. The goal is to buy a domain name, start the stack, write code, and have it
deployed.

GitLab CE 19.7.0 runs as separate containers, in place of the Omnibus image. This branch holds the
GitLab sources (to change them) and the compose file at the root (to run them), with its scripts in
`.00-pod/`.

Branches: `upstream/19.7` is the release as published, `custom/19.7` is the release plus our changes.

## The concept

```
                        https, port 443, one name per use
Internet / LAN ──▶  Caddy  ──┬─▶ gitlab.$DOMAIN     ─▶ workhorse ─▶ webservice, sidekiq ─▶ gitaly, postgres, redis
                             ├─▶ registry.$DOMAIN   ─▶ container registry
                             ├─▶ headlamp.$DOMAIN   ─▶ Kubernetes dashboard
                             └─▶ *.<owner>.apps.k3s.$DOMAIN ─▶ Traefik, inside k3s ─▶ your applications

 runners ── one for each top-level group, jobs as pods of k3s, no Docker socket
 k3s-1 ── Kubernetes, one server with the SQLite datastore of k3s (no failover)
```

- **One door.** Caddy is the only service that listens, in HTTPS on port 443. Nothing answers in HTTP.
  It holds the certificates: signed by Caddy itself by default, or from Let's Encrypt.
- **One name per use**, all under `DOMAIN`. The names have to resolve to the server.
- **GitLab is the identity provider.** Its accounts sign in to GitLab and to Kubernetes (OpenID). Who may
  do what in Kubernetes is decided by two GitLab groups, `k8s-admins` and `k8s-viewers`.
- **Kubernetes is where applications run.** An application declares `<name>.<owner>.apps.k3s.$DOMAIN` in its
  `Ingress`; Traefik routes it and Caddy gets its certificate the first time the name is visited.
- **The images are ours.** GitHub builds them from these sources and publishes them on ghcr.io, so the
  server only needs the compose file.

This is a setup for a lab: no Git over SSH, no scheduled backups, no object storage. CI jobs run as pods of k3s, in a namespace of their group. Telemetry is off: service ping, version check, product usage data, Snowplow, Sentry and Gravatar.

### What exists, and what does not yet

| Exists | Not yet |
|---|---|
| GitLab, registry, runners, Kubernetes, Headlamp, Caddy in HTTPS | A job of the CI deploying into Kubernetes: the API of k3s listens on the server only and the jobs have no credentials for it |
| Sign-in to Kubernetes with GitLab accounts, by group | Several domains, one per GitLab group, registered without restarting the stack |
| Images built by GitHub from the sources | Starting the agents of the repository `agents` on Kubernetes |

## Roadmap

In this order, each step on the one before.

1. **A domain on each GitLab group.** A text field in the header of a group, saved with the group. Only the owners
   of a top-level group edit it. Nothing uses the value yet.
2. **Caddy asks GitLab.** Caddy gets certificates for the applications of every group which has a domain,
   without restarting the stack, instead of the owners of `FLUX_REPOS` only.
3. **A deployment from the CI into Kubernetes.** The first slice exists: one GitLab agent and one namespace for each
   environment of each project, see Environment agents.
   Still to do: A project describes its application (`gitlab-cd.yml`: pods,
   ports, names) and a job deploys it into the namespace of its group. The runner gets credentials limited to
   that namespace.
4. **Rights follow the groups.** An `Ingress` may only use the names of the domain of its group, and the namespace
   of a group is created when the group is.
5. **The agents.** The directories of the repository `agents` start as pods on Kubernetes, with their firewall.
6. **Showcase sites.** The bare domain and `www` of a group, which do not follow the `apps` pattern.

## Set it up

You need a server with Docker Compose 2.23 or later, and a domain whose names resolve to it. For a test
without a real domain, put the names in the `hosts` file of the machines which use it:

```
192.168.1.10  gitlab.pod.test registry.pod.test headlamp.pod.test
```

```bash
git clone --depth 1 -b custom/19.7 https://github.com/Adsdworld/pod-gitlab-ce
cd pod-gitlab-ce
cp docker-compose.yml.example docker-compose.yml
cp .env.example .env && chmod 600 .env
nano .env                  # set DOMAIN, see the variables below
docker compose up -d       # the first start loads the database, count several minutes
docker compose exec webservice cat /srv/gitlab/config/initial_root_password
```

`docker-compose.yml` and `.env` are yours: git ignores them. After a `git pull`, compare them with the two
examples.

The NFS server of the cluster needs the `nfsd` module of the host kernel. It loads it itself, there is nothing
to do on the host.

Then open `https://gitlab.$DOMAIN` and sign in as `root`. The browser warns about the certificate: Caddy
signed it. Its authority is `ca.crt` in the data of Caddy (`docker compose cp caddy:/data/ca.crt .`); the
runner and Kubernetes already trust it. Docker clients which pull from the registry need
`registry.$DOMAIN` in the `insecure-registries` of their daemon.

| Variable | Effect |
|---|---|
| `DOMAIN` | required: `gitlab.`, `registry.`, `headlamp.` and `*.<owner>.apps.k3s.` under it |
| `LOCAL_CERTS` | certificates signed by Caddy, by default. Set it empty for Let's Encrypt, with a domain which points to the server |
| `K8S_DOMAIN` | domain of the applications and of Headlamp (`headlamp.` and `*.<owner>.apps.k3s.` under it), `DOMAIN` by default. For GitLab and Kubernetes on two servers |
| `FORMER_DOMAIN` | the `DOMAIN` that GitLab had before. `gitlab.` and `registry.` under it still answer, for the clones, the images and the runners which know them. Its names have to lead to this server. Empty by default |
| `LFS_S3_ENDPOINT`, `LFS_S3_ACCESS_KEY`, `LFS_S3_SECRET_KEY` | the files of Git LFS in an S3 storage, see Git LFS on another server. Empty by default: on the disk of GitLab, in the volume `shared` |
| `LFS_S3_DIRECT_DOWNLOAD` | empty: the downloads go through GitLab. `1`: GitLab sends the clients to `LFS_S3_ENDPOINT`, with an address signed for a few minutes |
| `DUCKDNS_API_TOKEN` | Let's Encrypt with the DNS challenge on a DuckDNS `DOMAIN`: one wildcard certificate `*.$DOMAIN` for `gitlab.`, `registry.` and `headlamp.`, so their names stay out of the Certificate Transparency logs and no inbound port is needed. Needs `LOCAL_CERTS` set empty. One more wildcard `*.<owner>.apps.k3s.$DOMAIN` for each owner of `FLUX_REPOS`. DuckDNS keeps one TXT value per domain, so wildcards asked at the same time may need a retry of Caddy |
| `CADDY_IMAGE` | image of Caddy: `ghcr.io/adsdworld/container-caddy-duckdns:latest` by default, Caddy with the DuckDNS module (the official `caddy:2` works without `DUCKDNS_API_TOKEN`) |
| `TUNNEL_PROXY_FROM` | addresses allowed to send the PROXY protocol to Caddy, for example `10.99.0.1/32`: the entry of the tunnel, see Behind a box without port forwarding. Empty by default: Caddy does not read it |
| `WG_PRIVATE_KEY`, `WG_PEER_PUBLIC_KEY`, `WG_ENDPOINT` | the tunnel, started with `--profile tunnel`: the private key of this side, the public key of the entry and its `host:port` (UDP, 51820 by default) |
| `WG_ADDRESS`, `WG_ALLOWED_IPS`, `WG_KEEPALIVE`, `WG_MTU` | `10.99.0.2/24`, `10.99.0.1/32` (only the entry goes through the tunnel), `25` and `1380` by default |
| `GITLAB_TAG` | version of our images: `custom-19.7` by default, a release tag or a commit |
| `SPRINT_TIME_ZONE` | time zone of the weekly sprints, `Europe/Paris` by default. Each top-level group and personal project gets one milestone `YY.WW` per ISO week, five years ahead, the board "Sprint planning" selects the one of the current week, and open issues of past weeks move to it. Empty: no sprints |
| `SCOPED_LABELS` | exclusive labels, on by default: adding `key::value` to an issue or a merge request removes the other label of the same `key`. Empty: off |
| `BOARD_LABELS` | label columns of a new board, `statut::disponible,statut::en cours,statut::en attente` by default, created on the top-level group or the personal project. Empty: no columns |
| `DEFAULT_LABELS` | labels created on each top-level group and personal project: priorities, types and languages by default. A removed label does not come back while one label of the list remains. Empty: none |
| `K8S_ADMIN_GROUP`, `K8S_VIEWER_GROUP` | names of the two GitLab groups whose members administer or see the cluster, `k8s-admins` and `k8s-viewers`: users, nothing else |
| `K8S_PLATFORM_GROUP` | name of the group of the project `platform` (its pipelines prepare the namespaces, with rights on the whole cluster), `k8s-platform` by default: root is its only member. A project found in `K8S_ADMIN_GROUP` by an earlier version is moved there at the start |
| `K8S_ENVIRONMENT_AGENTS` | `false` turns off the agents of the environments, see Environment agents. On by default |
| `K8S_PROTECTED_ENVIRONMENTS` | environments, comma separated, whose agent only serves protected branches, `production` by default |
| `K8S_MAX_ENVIRONMENTS` | environments of one project which may have an agent at the same time, `10` by default. Stopped and deleted environments do not count. Over it, the deploying job fails and says so in its log |
| `K8S_PURGE_ON_DELETE` | `false`: deleting an environment keeps its namespace and its data. By default the namespace goes with the environment, so that the cluster follows GitLab, except for the protected environments (`K8S_PROTECTED_ENVIRONMENTS`), whose data is only removed by hand |
| `CI_GROUP_RUNNERS` | `false` turns off the runners of the groups, see Group runners. On by default: they are the only runners of the stack |
| `CI_RUNNER_CONCURRENCY`, `CI_QUOTA_PODS`, `CI_QUOTA_CPU`, `CI_QUOTA_MEMORY` | limits of the runner of one group: jobs at the same time (`2`), pods (`6`), CPU and memory requested by all its job pods (`2`, `4Gi`). Guesses for a small machine, to be measured. Over the number of jobs they wait in GitLab; over the quota a job fails with the reason. A job container has 100m CPU and 128Mi requested, and 4 CPU and 1Gi as limit by default. The `cache:` of the jobs is kept on the claim `ci-cache` of the group (NFS, 20Gi asked, not enforced); a job which needs more sets `KUBERNETES_MEMORY_REQUEST` (up to `4Gi`) and `KUBERNETES_MEMORY_LIMIT` (up to `8Gi`) in its `.gitlab-ci.yml`, within the quota |
| `RUNNER_VERSION` | version of the image `gitlab/gitlab-runner` of the runners, `latest` by default |
| `K8S_SUBNET_PREFIX` | network of the stack, `172.30.99` by default: one for each stack of a server |
| `SHARED_DATA_DIR` | absolute path of a folder of the host for the data of the applications (StorageClass `shared`), one folder `<namespace>/<claim>` for each volume: a volume asked again under the same name, after a reset too, finds its data. Without it the data is in a Docker volume, removed with the others by a reset |
| `NFS_SERVER` | address of another NFS server, to use instead of the one of the stack |
| `FLUX_REPOS` | Git repositories which Flux deploys into Kubernetes, see below. `https://github.com/Adsdworld/pod-zulip` by default; set it empty to not install Flux |
| `FLUX_KEYS_DIR` | folder of the host with the keys of those repositories, `/srv/flux-keys` by default |

Secrets are generated in the `config` volume: back it up with the data volumes.

### Behind a box without port forwarding, or CGNAT

The stack listens on 443, and nobody reaches it when no port can be opened. A small server with a public
address, the **entry**, can carry the traffic: it routes the HTTPS by the name asked (SNI) without opening the
TLS, and sends it through a WireGuard tunnel which **the stack opens**. The certificates stay on the stack and
the entry sees nothing in clear.

```
visitor ─▶ name of the stack ─▶ entry :443 (nginx, SNI, PROXY protocol) ══ WireGuard ══▶ Caddy of the stack
                                                              opened from the stack, UDP 51820 of the entry
```

Only the entry goes through the tunnel (`WG_ALLOWED_IPS`): the traffic of the stack to the internet keeps its
own route.

1. On the entry: a `wg0` of `10.99.0.1/24` listening on UDP 51820 (open this port), with the public key of the
   stack as a peer (`AllowedIPs = 10.99.0.2/32`), and an nginx `stream`:

   ```nginx
   stream {
       map $ssl_preread_server_name $sni_upstream {
           hostnames;
           .example.com 127.0.0.1:8444;      # the names of the stack
           default      127.0.0.1:8445;      # anything else of this server
       }
       # nginx cannot choose the PROXY protocol by name: it is sent on the first hop, and each of the two
       # next ones decides what to do with it, keeping the address of the visitor
       server { listen 443; ssl_preread on; proxy_pass $sni_upstream; proxy_protocol on; }
       server { listen 127.0.0.1:8444 proxy_protocol; set_real_ip_from 127.0.0.1;
                proxy_pass 10.99.0.2:443; proxy_protocol on; }
       server { listen 127.0.0.1:8445 proxy_protocol; proxy_pass 127.0.0.1:8443; }
   }
   ```

2. On the stack, in `.env`, then `docker compose --profile tunnel up -d`:

   ```
   WG_PRIVATE_KEY=...                       # wg genkey
   WG_PEER_PUBLIC_KEY=...                   # public key of the entry
   WG_ENDPOINT=entry.example.net:51820
   TUNNEL_PROXY_FROM=10.99.0.1/32
   ```

The names of the stack point to the entry. The wildcard certificates come from the DNS challenge, so they need
no port either. The local network may still reach the stack directly, without the entry. The host needs the
WireGuard module of the kernel.

### GitLab and Kubernetes on two servers

The compose file starts everything on one server. Two small files keep one half of it each:

| File | Keeps |
|---|---|
| `docker-compose.gitlab.yml` | GitLab, its registry, Caddy for `gitlab.` and `registry.` |
| `docker-compose.k8s.yml` | k3s, its NFS server, Flux, Caddy for `headlamp.` and the applications |

```
                 gitlab. registry.                      headlamp. *.apps.k3s.
visitors ──────▶ server of GitLab ◀── https, 443 ────── server of Kubernetes ◀────── visitors
                                      agents, runners,
                                      images, sign-in
```

**Kubernetes calls GitLab, never the contrary.** The agents keep a connection open to GitLab and the deployments come
back through it, the runners ask for their jobs, k3s pulls the images from the registry. The API of Kubernetes stays
closed, no tunnel is needed, and Kubernetes can move to another server without telling GitLab.
When the link is down the applications keep running; no job and no deployment runs until it is back.

What it needs:

- names: `gitlab.$DOMAIN` and `registry.$DOMAIN` lead to the first server, `*.$K8S_DOMAIN` to the second one. A DuckDNS
  domain has a single address for all its names: use two domains, or [relay one of them](#one-domain-for-both-servers);
- certificates everybody knows on GitLab (`LOCAL_CERTS=`): Kubernetes does not know the authority of another Caddy.

On both servers `.env` holds the same `DOMAIN`, `K8S_DOMAIN` and `FLUX_REPOS`, and `COMPOSE_FILE`:

```bash
# server of GitLab: COMPOSE_FILE=docker-compose.yml:docker-compose.gitlab.yml
docker compose up -d
docker compose run --rm --no-deps -T --entrypoint tar setup -cf - -C /pod/oidc . > k8s-keys.tar

# server of Kubernetes: COMPOSE_FILE=docker-compose.yml:docker-compose.k8s.yml
docker compose run --rm -T handover < k8s-keys.tar
docker compose up -d
```

`k8s-keys.tar` holds the keys of the agent and of the runner of the platform, which has all rights on the cluster:
send it over SSH, then delete it from both servers. Copy it again when `FLUX_REPOS` gets a repository with `oidc=` or
`provision=`.

**Behind Dokploy.** Its Traefik already holds the port 443. `docker-compose.dokploy.yml`, added after
`docker-compose.gitlab.yml`, makes Traefik hand the two names to Caddy without opening the TLS. The command to give to
Dokploy is at the top of the file. Caddy still gets its own certificates.

**Splitting a stack which runs.** The volumes of GitLab (`config`, `pgdata`, `redisdata`, `repositories`, `uploads`,
`shared`, `registrydata`, `oidc`) go to the new server, with GitLab stopped and the same `GITLAB_TAG`. `config` holds the
keys which decrypt the database: without it the rest is lost. `k3sdata1`, `k3stoken`, `k3sjoin`, `caddydata`, `apphosts`, `oidc` and the data of the
NFS server stay with Kubernetes, which needs no handover then. The agents and the runners installed before still call the former
address of GitLab. On the server of GitLab:

```bash
docker compose run --rm --no-deps -T -e SCRIPT=reprovision platform
```

The next job of each group and the next deployment of each environment then install them again. When `DOMAIN` changes,
deploy every environment once: the images are pulled from the new name of the registry. The clones and the runners
outside of the stack need the new address too, or `FORMER_DOMAIN` to keep the former one.

### One domain for both servers

When all the names lead to the server of Kubernetes, a router there which reads the name of the TLS connection (SNI)
hands `gitlab.` and `registry.` to the server of GitLab. Both servers then have the same `DOMAIN` and `K8S_DOMAIN`, and
nothing changes for the clones, the runners and the images. With nginx:

```nginx
stream {
  map $ssl_preread_server_name $upstream {
    gitlab.example.org    203.0.113.10:443;   # server of GitLab
    registry.example.org  203.0.113.10:443;
    default               127.0.0.1:10082;    # Caddy of this server
  }
  server { listen 443; ssl_preread on; proxy_pass $upstream; }
}
```

GitLab is down when this server or its connection is, everything it sends goes through that connection, and it sees the
address of the router instead of the one of the visitor. Pods must be able to reach the public address from inside.

### A new, empty Kubernetes

GitLab knows the environments, their agents, the groups and the last deployment of each environment: a new k3s is
filled from GitLab alone. Start it with the handover above and wait until the service `flux` has ended with
`runner: the runner of the project platform is installed`. It gives up after five minutes when the first images come
slowly: `docker compose up -d flux` runs it again. Then, on the server of GitLab, the command of `reprovision.rb` above
and the same one with `SCRIPT=redeploy`, which runs the last successful deployment of each environment again, production first, on the same
commit, two at a time (`-e BATCH=3` for three). `-e DRY_RUN=1` only lists them, `-e ONLY=group/project` takes some of them.

GitLab does not have the volumes of the applications (`nfsdata`, keep it: a volume claim with the same name finds its
files again), the keys of Flux in `FLUX_KEYS_DIR`, and what somebody added to the cluster by hand.

### Git LFS on another server

The files of Git LFS may be too big for the server of GitLab. `docker-compose.lfs.yml` serves the folder which holds
them over S3 ([VersityGW](https://github.com/versity/versitygw)), and GitLab reads and writes them there. Only LFS goes there: when the link is down GitLab
works, except for the LFS files.

The objects are plain files under the names GitLab gives them on a disk, so **a folder which GitLab already filled is
served as it is, without a copy**.

1. On the server which has the disks, next to Kubernetes here:

   ```
   COMPOSE_FILE=docker-compose.yml:docker-compose.k8s.yml:docker-compose.lfs.yml
   LFS_DATA_DIR=/path/of/lfs-objects       # the folder which contains 00, 01, ... ff
   LFS_S3_ACCESS_KEY=...                   # openssl rand -hex 16
   LFS_S3_SECRET_KEY=...                   # openssl rand -hex 32
   LFS_UPSTREAM=lfs:7070                   # Caddy answers on https://lfs.$K8S_DOMAIN
   ```

2. On the server of GitLab, the same two keys and `LFS_S3_ENDPOINT=https://lfs.$K8S_DOMAIN`, then
   `docker compose up -d`.
3. Once, for the files which were there before: the command of `reprovision.rb` above, with `/pod/bin/lfs-remote.rb`.
   It looks for each file on the other server and records those it finds with the right size.

By default a file goes through the server of GitLab in both directions. With `LFS_S3_DIRECT_DOWNLOAD=1` the downloads go
straight from the server of the disks to the client: better when the jobs of the CI run next to the disks. The uploads
always go through GitLab. The files sent this way belong to `root` on the disk. GitLab deletes there the files which no project uses any more, as it did on its own disk.

### Backups

`docker-compose.backup.yml` copies GitLab into one encrypted file while it runs: both databases, the configuration and
its keys, the repositories, the uploads, the artifacts, the packages and the images of the registry. Git LFS is not in it.

```bash
# in .env: COMPOSE_FILE=docker-compose.yml:docker-compose.gitlab.yml:docker-compose.backup.yml
#          BACKUP_GPG_KEY=<output of: gpg --export NAME | base64 -w0>
docker compose run --rm backup            # the file is in the volume "backups", its name and its size are printed
```

`BACKUP_PLAIN=1` makes a `.tar.gz` which is not encrypted: whoever reads it has the code, the accounts and the secrets.

Otherwise only the private key opens the file: keep it away from the server. Copying the file to another server and removing the
old ones is up to you. `BACKUP_REGISTRY=` leaves out the images, which are then to build again.
`BACKUP_ARTIFACTS=` leaves out the logs and the files of the CI jobs.

To restore, start only the database on a server with new volumes, the same `GITLAB_TAG` and the same compose files. The
file is decrypted where the private key is:

```bash
docker compose up -d postgres
gpg -d gitlab_complet-*.tar.gpg | ssh SERVER 'cd STACK && docker compose run --rm -T --no-deps restore'
docker compose up -d
```

**To a server without SSH**, behind Dokploy for example, the file goes through a third server which both call. It gives
an account with three orders, `put NAME BYTES`, `get NAME` and `list`. The new server makes its own keys, and the private
halves never leave it:

```bash
docker compose run --rm backup-keys       # new server: prints SSH, for the account, and GPG, for BACKUP_GPG_KEY
# on both: BACKUP_SSH=user@host   BACKUP_SSH_KNOWN_HOST=<output of: ssh-keyscan -t ed25519 host>
docker compose run --rm backup            # former server: the file is also sent
RESTORE_FILE=gitlab_complet-….tar.gpg docker compose run --rm restore      # new server
```

In Dokploy each of these lines is the command of the service for one deployment (`compose … run --rm backup-keys`), its
output is in the logs of the deployment. Whoever holds the volume `backupkeys` can open the files made for it: use
another GPG key for the backups to keep.

**Every night**, `docker-compose.backup-nightly.yml` is a stack of its own next to GitLab, which can be changed without
touching it. Its first backup starts at once. The other server removes the old ones; only the last stays here.

```bash
# in its .env: GITLAB_PROJECT=<Compose project of GitLab>, BACKUP_GPG_KEY or BACKUP_PLAIN=1,
#              BACKUP_SSH, BACKUP_SSH_KNOWN_HOST, BACKUP_HOUR=2 (UTC)
docker compose -p backup-nightly -f docker-compose.backup.yml -f docker-compose.backup-nightly.yml up -d
```

`restore` erases nothing: it refuses a GitLab which already started. A copy acts like the original (webhooks, mails,
schedules): to only look at it, start `webservice workhorse registry` instead of everything.

### Check that it works

```bash
docker compose ps                                          # every service healthy, or exited with 0 for the one-shot ones
curl -k https://gitlab.$DOMAIN/users/sign_in               # 200
docker compose exec k3s-1 kubectl get nodes                # one node Ready
```

## Applications from Git (Flux)

```
FLUX_REPOS=ssh://git@github.com/owner/repo.git//folder,https://github.com/owner/public-repo//k8s?ref=custom/1.0
```

A list of repositories, separated by commas. After `//` comes the folder of the repository to apply, its root
without it. After `?` come options separated by `&`: `ref=<branch>`, `main` without it, `groups=<service>:<port>`, which also serves
`<service>.<group>.apps.k3s.$DOMAIN` from this Service for every group listed in the volume `apphosts`, `provision=<path>`, with `groups`, by which GitLab creates the Zulip organizations of the groups, and `oidc=<path>` for the
sign-in with GitLab: GitLab gets an application whose redirection is `https://<stack.host><path>`, and the namespace
a Secret `stack-oidc` with `client_id`, `client_secret` and `issuer`; `stack.issuer` is then set. Each namespace holds a ConfigMap `stack` whose
`values.yaml` gives `stack.domain`, `stack.appsDomain` (`<owner>.apps.k3s.$DOMAIN`) and `stack.host`
(`<repository>.<owner>.apps.k3s.$DOMAIN`), for the `valuesFrom` of a HelmRelease. The names of the `Ingress` of a
repository must end with its `appsDomain`. At each `docker compose up`, once the node is ready, the service `flux`
installs Flux and tells it to follow each repository. Then Flux applies what the repository says, and keeps doing it.

The keys of a repository are in `FLUX_KEYS_DIR`, outside the stack, so that a reset keeps them:

```
/srv/flux-keys/<owner>/<repo>/deploy-key    private SSH key, its public half a read-only deploy key of the repository
/srv/flux-keys/<owner>/<repo>/age.agekey    optional, decrypts the SOPS secrets of the repository
```

`<owner>` and `<repo>` are in lower case. A public `https` repository needs no deploy key. The host key of the Git
server is recorded the first time it is reached.

### One namespace for each repository

A repository is confined to the namespace `<owner>-<repo>`, in lower case:

- Flux applies it with rights on that namespace only, without references to another one;
- its pods cannot be privileged, mount the host or an NFS server, nor add a capability other than `NET_ADMIN`;
- its services are `ClusterIP`;
- its pods reach each other, the DNS and the outside, but not the other namespaces, the NFS server or the API;
- the members of the GitLab group `<owner>` can read it, without the secrets.

It cannot install objects of the whole cluster, such as definitions of custom resources. Its `Ingress` hosts are
not restricted yet. A secret encrypted with SOPS must name its namespace. A repository removed from the list is
left as it is: `kubectl delete namespace <name>` removes it.

No job has the Docker socket: the jobs are pods of k3s, with no access to the cluster nor to the local network (see Group runners). Images are built with rootless BuildKit.

```bash
docker compose logs flux
docker compose exec k3s-1 kubectl get gitrepositories,kustomizations,helmreleases -A
```

## Agents fleets

`POST /api/v4/groups/<group>/agent_fleet` creates the three projects of a fleet in a group: `agents` (how each
agent behaves), `agents-data` (their state) and `agents-fleet` (which one runs, with which secrets). A maintainer
or an owner of the group can do it. The parameters are optional: `token`, a Claude token; `subgroup`, the path of a
subgroup to create the fleet in.

The key of the fleet is the CI/CD variable `SOPS_AGE_KEY` of `agents-fleet`, protected, and `main` of `agents` and
`agents-fleet` is for maintainers only. `POD_AGENT_INSTANCE` names the instance of the stack in `agents-fleet`.

The New project page of a group has a card which does the same. `agents-fleet` is deployed like any project with environments: its
`.gitlab-ci.yml` runs `deploy.sh` (Helm, SOPS) in the namespace of its environment `production`, nothing in the cluster follows the repository. The data of the agents are saved in `agents-data` with
an access token of this project, which expires after one year.

## What to read, in this order

1. **This file**, for the shape of the stack.
2. **`docker-compose.yml.example`**, at the root. The header lists the variables; then the services. The
   `configs:` at the end hold the scripts of Caddy (`caddy`) and of k3s (`k3s`), and the Kubernetes manifests
   of Headlamp and of the rights (`headlamp`).
3. **`.00-pod/image/setup.sh`**: the first service. It generates the secrets once and writes
   `gitlab.yml`, `database.yml`, `registry.yml`... at each start.
4. **`.00-pod/image/settings.rb`, `oidc.rb`**: run after the migrations. They switch off the
   telemetry and create the OAuth application of Kubernetes
   and the two groups.
5. **`.00-pod/build/Dockerfile`** and **`.00-pod/build.sh`**: how the images are built from the sources.
6. **`.github/workflows/images.yml`**: what builds and publishes them. **`.00-pod/gitlab-ci.yml`** is the
   same delivery as a pipeline of our own GitLab, which replaces the root `.gitlab-ci.yml` of GitLab.
7. The rest of the repository is GitLab itself, as in the release. The diff of `custom/19.7` against
   `upstream/19.7` shows what we changed.

The scripts of `.00-pod/image/` are copied into the `toolbox` image: a change to them takes effect after
the images are built again, not when the compose file restarts.

## Services

| Service | Role |
|---|---|
| `postgres`, `redis` | databases, the official images |
| `gitaly` | Git repositories |
| `webservice`, `workhorse` | web interface and API |
| `sidekiq` | background jobs |
| `registry` | container registry |
| `caddy` | the only entry, HTTPS on 443 |
| `k3s-1` | Kubernetes (one server, SQLite), with Traefik and Headlamp |
| `setup`, `migrations`, `registry-migrations`, `k3s-token` | run once at each start |

The GitLab components run GitLab's Cloud Native images, or the ones built from these sources.
The runners are not services of the compose file: the manager of each one is a Deployment in `ci-system` of k3s.

## Kubernetes

The Kubernetes API listens on the server only, ports 6443 to 6445.

```bash
docker compose exec k3s-1 kubectl get nodes
docker compose exec k3s-1 kubectl -n kube-system create token headlamp-admin   # full rights
```

The accounts of GitLab sign in to Kubernetes: on `headlamp.$DOMAIN`, and on the API with their OpenID token.
The members of the GitLab group `k8s-admins` have all rights, those of `k8s-viewers` can read everything but the
secrets. Both groups are created at each start, with `root` in them. The others have none until a role binds
`gitlab:<username>` or `gitlab:<group>`.

There is one server and no failover: updating it (`K3S_1_VERSION`, one minor version at most, and keep the
variable afterwards) stops Kubernetes for a minute, and the applications keep running meanwhile.

```bash
K3S_1_VERSION=v1.34.2-k3s1 docker compose up -d --wait --no-deps k3s-1
```

`K3S_MEMORY_LIMIT` (for example `14g`) caps the memory of the container, so that a CI job cannot starve GitLab and the
databases on the same host.

A stack that ran three servers with etcd cannot become one in place: the datastore is another one. Save the objects
(`kubectl get ... -o yaml`), remove the volume `k3sdata1` and start again, then apply them back.

The k3s containers are privileged, and `up` raises `fs.inotify.max_user_instances` on the host.

## Environment agents

Each environment of a project (`environment: name: ...` in `.gitlab-ci.yml`) gets its own GitLab agent and its own
namespace `p<project id>-<environment>`, so that a job deploys into the environment it declares and nowhere else.
Anyone who can push CI configuration can create an environment.

- The first job with `environment: ... action: start` waits until the agent is ready (at most five minutes: the
  job fails with `unmet_prerequisites` after that, and a retry resumes). The agent is registered in the
  project itself (GitLab only authorizes an agent for the projects of its own top-level group), with its `.gitlab/agents/<name>/config.yaml` on the default branch (only that project and that
  environment may use it, and only protected branches for `K8S_PROTECTED_ENVIRONMENTS`); changing it takes a merge into that branch.
  When nobody can push to the default branch, the platform cannot write this file: the job fails and its log gives the
  file to add with a merge request. The app template adds those of its environments itself.
  A job selects it with `kubectl config use-context <project path>:p<project id>-<environment>`.
- The registry of GitLab refuses anonymous pulls of private projects and the agent does not set that up, so each
  environment has a deploy token (`env-agent-<agent>`, `read_registry` only, valid 30 days) stored by the platform job
  as the image pull secret `registry` of the namespace and of its default service account. It is replaced, by a daily job
  (`RegistryRenewalWorker`, 03:30), once less than ten days are left, and revoked with the environment.
  The same daily job puts the reference back in the service accounts which lost it; no pod is restarted. The platform job
  fails when the reference cannot be set.
- The environment is linked to its agent and namespace (Edit environment), so that its Kubernetes overview shows the pods;
  the configuration of the agent authorizes the project for that (`user_access`). A daily job (`SyncWorker`, 03:40) brings
  the agents which run already up to date.
- The platform job `env-agent` creates the namespace (labelled like the tenants: the same admission rules) and runs agentk
  in `gl-<namespace>`, which can reach GitLab, unlike the applications.
- Stopping an environment scales its applications down to zero (its own namespace only, data and volumes stay), scales agentk
  down and revokes its token. The next deployment brings the applications and the agent back.
  Deleting an environment, or the project, removes the agent and its config, and its namespace with its data, except
  for the protected environments (`K8S_PROTECTED_ENVIRONMENTS`, production by default) and with `K8S_PURGE_ON_DELETE=false`.
- A project has at most `K8S_MAX_ENVIRONMENTS` (10) environments with an agent, stopped ones excluded. Over it, nothing is
  provisioned and the job fails with the limit and the variable in its log.
- The projects of the platform itself are not held, and `K8S_ENVIRONMENT_AGENTS=false` turns the whole mechanism off.
- The state is in `project_environment_agents`. Names come from `Gitlab::EnvironmentAgent::Naming`: at most 60
  characters, a hash is added when the slug had to be changed.

### Group runners

The only runners of the stack (`plan-ci-runners.md`). `CI_GROUP_RUNNERS=false` turns the mechanism off, and then no job runs.

- The first job of a top-level group is held (like the first deployment of an environment) until the runner of the group
  is ready; the platform job `group-runner` makes it. Projects of a user namespace, and the project `platform`, are not
  held.
- The runner (type group, jobs without a tag) is made in GitLab by
  `Namespaces::CiRunners::ProvisionService`. The platform pipeline creates the namespace `ci-g<group id>` (job pods:
  baseline pod security, a quota, default limits, a network policy without the local network, the cluster or the API) and
  the manager of the runner in `ci-system`. The state is in `namespace_ci_runners`.
- A runner which is not ready in five minutes drops the job with its reason in the log; retrying the job goes on.
- Deleting a top-level group removes its namespace and its manager. Subgroups share the runner of their top-level group.
- Limits: the variables above, for every group. A limit for one project only would be a runner of the project.

Checked on a stack: first job of a new group, runner and manager made, a BuildKit build pushed to the registry, deletion of the group removing both. Not checked: no spec has been run; with `LOCAL_CERTS` set no runner is made at all (the managers cannot trust the local authority yet); `.00-pod/gitlab-ci.yml` (our own delivery pipeline) needs Docker and runs nowhere in the stack: use GitHub Actions or a runner of your own for it.

Not done yet: the domain `<service>.<environment>.<group>.apps.k3s.$DOMAIN` (the Ingress rule already accepts it, Caddy
certificates and routes do not), private environments, existing projects (only environments deployed after the update
get an agent).

### A runner next to GitLab

When Kubernetes is on another server, `docker-compose.runner.yml` adds one runner for one group on the server of GitLab,
as a stack of its own. It makes its runner in GitLab itself, no token to copy.

```bash
# in its .env: DOMAIN, GITLAB_PROJECT=<Compose project of GitLab>, CI_LOCAL_RUNNER_GROUP=<group>
docker compose -p ci-runner -f docker-compose.runner.yml up -d
```

The jobs share `CI_LOCAL_RUNNER_MEMORY_MB` (`2048`) of memory. Each one reserves its part before it starts, and as many run
as fit, `CI_LOCAL_RUNNER_JOBS` (`16`) at most. The processors are not reserved: the jobs divide them.

```yaml
check:rust:
  variables:
    CI_JOB_MEMORY: 1500M # or 2G; the job and its services together
```

| The job | It reserves |
|---|---|
| has `CI_JOB_MEMORY` | this |
| has nothing, but already ran here | the most it took, a quarter more, and 64 MB (256 MB at least) |
| has nothing and never ran here | `CI_LOCAL_RUNNER_JOB_MEMORY_MB` (`1024`) |
| asks for more than everything | everything, so it runs alone |

GitLab gives a job before its memory is known. So when a job waits for memory, this runner takes no other one: the next
jobs go to the other runners, and small jobs never overtake a big one. The time a job waits counts in its timeout.
The runner also takes no job while less than `CI_LOCAL_RUNNER_JOB_MEMORY_MB` is free.

A job can take more than it reserved as long as the others leave room. When all of them together take more than
`CI_LOCAL_RUNNER_MEMORY_MB`, the one which is the most over its part loses its biggest process (exit code 137), and it
reserves more the next time. The logs of `ci-runner` say what each job reserved and took.

The jobs run in a Podman without root inside one container, not in the Docker of the server. This container takes at most
`CI_LOCAL_RUNNER_MEMORY` (`2350m`, to keep about 300 MB above `CI_LOCAL_RUNNER_MEMORY_MB`),
`CI_LOCAL_RUNNER_MEMORY_AND_SWAP` (`3850m`) and `CI_LOCAL_RUNNER_CPUS` (`3`), and over `CI_LOCAL_RUNNER_DISK_GB` (`12`)
everything the current jobs do not use is removed (one job alone can go over it). It runs with seccomp and AppArmor turned
off, which Podman needs: only jobs of people you trust. To remove the runner, `docker compose down` and delete it in the group.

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
| Stylesheets (SCSS, Tailwind) | with `BUILD_STYLES=1`, which makes the build much longer |
| `Gemfile.lock` | with `BUILD_GEMS=1`, otherwise the build stops |
| Gitaly, registry, GitLab Shell | no, their sources are other repositories |

## Images built by GitHub

The workflow `.github/workflows/images.yml` builds each push on `custom/**` and each `v*` tag, and
publishes `ghcr.io/adsdworld/pod-gitlab-ce/<component>`, tagged with the commit and with the branch
or tag name (`custom-19.7`). The packages must be public, or the server signed in to ghcr.io.
`BUILD_STYLES` and `BUILD_GEMS` are read from the variables of the repository (Settings, Secrets and
variables, Actions). `docker compose up` does not pull a tag which is already on the server: use
`docker compose pull` to get the new images.

## App template (new project page)

The card **Create an app with environments** of the page of a new project (in a group, for its maintainers) creates a
project from `lib/gitlab/environment_agent/template`: an nginx page, with the environments production and
preview (see Environment agents), each deployed by the protected branch of the same name; `production` is the default
branch. Nobody pushes to them directly; Developers merge into `preview`, Maintainers into `production`. The markers `__APP__`, `__GROUP__` and `__DOMAIN__` are replaced when the
files are committed; the first pipeline of each branch deploys its environment.
Service: `Projects::AppTemplates::CreateService`.
