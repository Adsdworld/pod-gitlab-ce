# Plan: CI runners without the Docker socket

Status: steps 1 to 4 are written. Step 4 (remove the instance runners and the Docker socket) is in the code, the live instance runners are removed by hand once it is deployed.

## Why

The runner of the stack has the Docker socket of the host, and so do the jobs of the runner `container`
(`.00-pod/image/runners.rb` mounts it into them). The runner `bash` is a `shell` executor inside the container of the
runner. Whoever can run a CI job takes control of the machine (see "The runner of GitLab has the Docker socket" in the
README). The socket is there so that jobs can `docker build` and `docker push` images.

## Target

- **No instance runner, no Docker socket.** Jobs run as pods of k3s (Kubernetes executor), one pod for each job,
  deleted when it ends. A job without a tag goes to a container too: there is no `shell` executor any more.
- **One runner for each top-level group**, created when the group needs it, like the GitLab agent of an environment.
  It lives in a namespace `ci-<group>` with a quota.
- **One runner for the project `platform` only**, created when the stack starts. Its pipelines (`env-agent`) only need
  `kubectl` through the agent, not the socket. It breaks the circle: the platform pipeline creates the other runners.
- **Loud failures.** A job whose runner is not ready, whose quota is reached or whose pod does not start fails with a
  named reason. It does not wait in silence.
- **Where jobs run is a setting of the nodes, not of the code**: the jobs of CI select nodes by a label (`ci=true`, with
  a taint so that nothing else goes there). Today the nodes of the NAS with low limits, later nodes of a bigger
  machine, or a remote cluster.

## Steps, in this order

The old runner stays until the end: the platform pipeline needs a runner to create the new ones, and the builds of the
applications need the replacement of `docker build` first. It is also the way back.

### 1. Remove the tags

- Remove `tags: [container]` from `.00-pod/image/platform/.gitlab-ci.yml`, from the template of the applications
  (`lib/gitlab/environment_agent/template/.gitlab-ci.yml`) and from the documentation.
- The runners of the groups answer to untagged jobs and keep the tag `container` while the pipelines are migrated, so
  that a job which still asks for it is not stuck (a job needs its tags on the runner).
- Pipelines in other projects (the landing page) change when their owners decide.

### 2. Create the runners on demand in k3s

- a. The runner of `platform`: a project runner created by `runners.rb` at the start, Kubernetes executor, namespace
  `ci-platform`. The manager is a Deployment applied to k3s at the start (to read: which service applies manifests,
  `flux` does it for the agent of the platform).
- b. A record for each group (new table, migration), states like `Projects::EnvironmentAgent`. The first job of a group
  is held until its runner is ready, like `Gitlab::Ci::Build::Prerequisite::EnvironmentAgent`.
- c. A service and a worker: create the group runner in GitLab (authentication token), then a job of the platform
  pipeline creates `ci-<group>` (namespace, ResourceQuota, ServiceAccount and Role limited to it) and the manager of
  the runner. Deleting the group removes all of it (a teardown worker, like the agents).
- d. Errors with a name in the job: no runner yet, quota reached, pod not started (`poll_timeout`).
- e. Limits, as variables of the compose (and `.env.example`), for each group, with modest defaults:
  - `CI_RUNNER_CONCURRENCY=2` jobs at the same time, so that the queue is in GitLab and visible, not pods `Pending`
    which fail after `poll_timeout`;
  - `CI_QUOTA_CPU=2`, `CI_QUOTA_MEMORY=4Gi` for the namespace;
  - CPU and memory requested and limited for each job pod.
  The defaults are guesses for a 4-CPU machine: to be measured, not to be trusted.

### 3. Build images without the socket

- Replace `docker build` / `docker push` in the template and in the pipelines of the stack with BuildKit without root,
  with the cache exported to the registry (a shared `buildkitd` would share layers between groups: not by default).
- To validate on a running stack first: rootless BuildKit needs relaxed seccomp (no privileged mode) and nobody has
  tried it on this k3s.

### 4. Remove the old runner

- The Docker socket of the service `runner` and of the jobs, the instance runners `container` and `bash` of
  `runners.rb`, `RUNNER_NETWORK`, and the sentences about the socket in the README.
- Only when steps 2 and 3 have been checked on a stack.

## Remote runners (later)

A list of runners on other machines (`REMOTE_RUNNERS=name:tag1+tag2,...` in `.env.example`): the stack creates them in
GitLab and writes their tokens to a file readable by root only; the remote host registers with it and polls GitLab
over HTTPS (only outgoing connections). Tags are mandatory on them, and they are limited to a group or protected.

## Not checked yet

- No spec has been run for anything in this repository.
- Which service applies the manifest of the first manager when the stack starts.
- The rights the Kubernetes executor needs in its namespace, and whether the manager reloads its configuration when
  it changes.
- Whether GitLab 19.6 orders the jobs of instance runners fairly between projects (not needed with runners of groups).
- The time a job pod takes to start on this cluster: measure before promising anything for very small jobs (and
  prefer `rules:exists` / `rules:changes`, which need no job at all).
- The risk that CI pods on the nodes of a small machine make the restarts of k3s under load worse (they have been seen:
  `leaderelection lost for k3s`): the quota and the label of the nodes are there for that.
