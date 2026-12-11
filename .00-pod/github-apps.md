# GitHub Apps of the synchronization

A GitHub App belongs to one namespace: a user (personal namespace) or a group. It serves the projects of that
namespace and of its subgroups, and nothing else. A subgroup can have its own App, which then wins for its projects.
There is no instance-wide App and no sharing between namespaces: to use GitHub elsewhere, register another App there.

| Action | Who |
|---|---|
| Register, replace or remove the App of a namespace | Owner of the group, the user for a personal namespace, instance administrators |
| Import a repository, add or remove an upstream, synchronize now | Maintainers of the group, the user for a personal namespace, instance administrators |
| See the state of the synchronization of a project | Everyone who can read the project (the error text only for maintainers) |

The private key and the webhook secret are encrypted in the database, written once and never returned.

## Create an App in one click

`/-/github_app?namespace_id=<id>` shows the page of a namespace. "Create the GitHub App" posts a manifest to GitHub
(on the account of the user, or on an organization named in the page), GitHub asks for a confirmation and sends the
user back with a code, and GitLab exchanges it for the App, its key and its webhook secret. Then install the App
on the repositories to synchronize.

The manifest asks for read and write on repository contents and on workflows, read on metadata, and the push event.
Its webhook is `/-/github_app/webhook`: GitLab finds the App from the header `X-GitHub-Hook-Installation-Target-ID`
and checks the signature with the secret of that App.

## API

```
GET    /namespaces/:id/github_sync_app
PUT    /namespaces/:id/github_sync_app        app_id, private_key, webhook_secret
DELETE /namespaces/:id/github_sync_app
GET    /namespaces/:id/github_sync_app/repositories
```

`PUT` also adopts an App registered before the namespaces existed (no owner) when it has the same `app_id`.
Without an App for its namespace, the upstreams of a project report `no GitHub App is registered for this namespace`.
