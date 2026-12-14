# platform

The pipelines of the stack. They have rights on the whole cluster through the GitLab agent of this project: only the
administrators of Kubernetes have access to it.

GitLab starts a pipeline here (`ENV_AGENT_ACTION`) when the first job of an environment needs its agent: it prepares the namespace of the environment, with the same
rules as the other applications, and installs in it an agent which has rights on this namespace only. An agents fleet is deployed the same way, like any project.

The stack writes these files at each start.
