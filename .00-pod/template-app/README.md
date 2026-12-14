# __APP__

A web page served by nginx, with its environments on the Kubernetes cluster of the stack.

| Environment | Follows | Deploys | Address |
|---|---|---|---|
| production | `main` | automatic at each merge | `https://__APP__.__GROUP__.apps.k3s.__DOMAIN__` |
| develop | `develop` | automatic at each merge | `https://__APP__-develop.__GROUP__.apps.k3s.__DOMAIN__` |
| preview | any branch | manual, shows a branch in public | `https://__APP__-preview.__GROUP__.apps.k3s.__DOMAIN__` |
| custom | any branch | manual, to try something | `https://__APP__-custom.__GROUP__.apps.k3s.__DOMAIN__` |

`develop`, `preview` and `custom` are public until the VPN exists: keep nothing secret in them.

The first deployment of an environment makes the platform create its GitLab agent and its namespace; it takes a few minutes.
The pipeline is in `.gitlab-ci.yml`, the manifests in `k8s/` (kustomize: `base` and one overlay per environment).
Production runs 2 to 5 pods (autoscaling) and keeps at least one available during maintenance.
