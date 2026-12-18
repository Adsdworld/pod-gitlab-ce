# Study (draft, set aside): SHARED_DATA_DIR and FLUX_KEYS_DIR

Question: can `SHARED_DATA_DIR` and the Flux keys folder be removed, and do they conflict with "Create an agents fleet"?

## Findings (from the code, nothing run)

- `SHARED_DATA_DIR` is **not** specific to the agents fleet. It is the host folder behind the NFS export (`docker-compose.yml.example`, `${SHARED_DATA_DIR:-nfsdata}:/export`) of the default StorageClass `shared`, so every PVC of the cluster (applications, Flux apps such as Zulip, project environments) lives there. The fleet and project agent manifests (`fleet-agent.yaml`, `project-agent.yaml`) mount no volume besides a token secret.
- It is optional: unset, the data is in a Docker volume `nfsdata`, which a reset (`docker compose down -v`) removes. Removing the variable loses persistence across resets, not the feature.
- `FLUX_KEYS_DIR` (`/srv/flux-keys`, mounted read-only into the `flux` service) holds deploy keys and SOPS age keys of **private** repositories. A public `https` repository (pod-zulip) needs none, so it is only useful for private repos.
- Nothing here depends on the agents fleet or on the environment agents; removing either does not conflict with them.

## Options

1. Keep both, drop them from `.env.example` (done: defaults live in the compose file).
2. Drop `FLUX_KEYS_DIR` and private-repo support (SSH deploy keys, SOPS) if Flux is only for pod-zulip. Smaller flux service.
3. Keep `SHARED_DATA_DIR` as the only persistence knob; rename it if it is confusing.

Decision pending.
