# __APP__

A web page served by nginx, with its environments on the Kubernetes cluster of the stack.

| Environment | Follows | Deploys | Address |
|---|---|---|---|
| production | `production` | automatic at each merge | `https://__APP__.__GROUP__.apps.k3s.__DOMAIN__` |
| preview | `preview` | automatic at each merge | `https://__APP__-preview.__GROUP__.apps.k3s.__DOMAIN__` |

Each environment follows the branch of the same name. Open a merge request into `preview` to show the work, then merge
`preview` into `production`. Both branches are protected: nobody pushes to them directly, Developers merge into
`preview` and Maintainers into `production`.

`preview` is public: keep nothing secret in it.

The first deployment of an environment makes the platform create its GitLab agent and its namespace; it takes a few minutes.
The pipeline is in `.gitlab-ci.yml`, the manifests in `k8s/` (kustomize: `base` and one overlay per environment).
Production runs 2 to 5 pods (autoscaling) and keeps at least one available during maintenance.
