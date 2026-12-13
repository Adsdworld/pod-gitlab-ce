# platform

The pipelines of the stack. They have rights on the whole cluster through the GitLab agent of this project: only the
administrators of Kubernetes have access to it.

GitLab starts a pipeline here when an agents fleet is created: it prepares the namespace of the fleet, with the same
rules as the other applications, and installs in it an agent which has rights on this namespace only.

The stack writes these files at each start.
