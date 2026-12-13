# frozen_string_literal: true

module Gitlab
  module AgentFleet
    class Content
      CHART_URL = 'https://github.com/Adsdworld/container-agent-claude.git'

      def initialize(fleet:, public_key:, backup_token: nil)
        @fleet = fleet
        @public_key = public_key
        @backup_token = backup_token
      end

      def files(project)
        case project
        when :agents_project then agents
        when :data_project then { 'README.md' => data_readme }
        when :fleet_project then fleet_files
        end
      end

      private

      attr_reader :fleet, :public_key, :backup_token

      def instance
        ENV['POD_AGENT_INSTANCE'].presence || 'default'
      end

      def agents
        {
          'README.md' => agents_readme,
          '.claude/skills/create-agent/SKILL.md' => create_agent_skill,
          'hello-world/bible.md' => hello_world_bible,
          'hello-world/kustomization.yaml' => yaml(
            'apiVersion' => 'kustomize.config.k8s.io/v1beta1', 'kind' => 'Kustomization',
            'generatorOptions' => { 'disableNameSuffixHash' => true },
            'configMapGenerator' => [{ 'name' => 'agent-config-hello-world', 'files' => ['bible.md'] }])
        }
      end

      def fleet_files
        root = "instances/#{instance}"
        {
          'README.md' => fleet_readme,
          '.gitlab-ci.yml' => fleet_pipeline,
          ".gitlab/agents/#{::Gitlab::AgentFleet::Cluster::FLEET_AGENT}/config.yaml" => fleet_agent_config,
          ".gitlab/agents/#{::Gitlab::AgentFleet::Cluster::VIEWER_AGENT}/config.yaml" => viewer_agent_config,
          'flux.yaml' => flux_objects,
          '.sops.yaml' => sops_rules,
          "#{root}/kustomization.yaml" => yaml(
            'apiVersion' => 'kustomize.config.k8s.io/v1beta1', 'kind' => 'Kustomization',
            'resources' => %w[sources.yaml agent-configs.yaml defaults.yaml secrets/claude.sops.yaml
              secrets/backup.sops.yaml agents/hello-world.yaml]),
          "#{root}/sources.yaml" => sources,
          "#{root}/agent-configs.yaml" => agent_configs,
          "#{root}/defaults.yaml" => defaults,
          "#{root}/agents/hello-world.yaml" => hello_world_release,
          "#{root}/secrets/claude.sops.yaml" => ::Gitlab::AgentFleet::Keys.encrypt(claude_secret, public_key),
          "#{root}/secrets/backup.sops.yaml" => ::Gitlab::AgentFleet::Keys.encrypt(backup_secret, public_key)
        }
      end

      def namespace
        ::Gitlab::AgentFleet::Cluster.namespace_for(fleet.namespace)
      end

      def fleet_pipeline
        yaml('flux' => {
          'tags' => ['container'],
          'image' => { 'name' => ::Gitlab::AgentFleet::Cluster::IMAGE, 'entrypoint' => [''] },
          'rules' => [{ 'if' => '$CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH && $FLEET_NAMESPACE' }],
          'environment' => {
            'name' => ::Gitlab::AgentFleet::Cluster::ENVIRONMENT,
            'kubernetes' => {
              'agent' => "#{fleet.fleet_project.full_path}:#{::Gitlab::AgentFleet::Cluster::VIEWER_AGENT}",
              'dashboard' => {
                'namespace' => namespace,
                'flux_resource_path' =>
                  "kustomize.toolkit.fluxcd.io/v1/namespaces/#{namespace}/kustomizations/flux-repo"
              }
            }
          },
          'script' => [
            "kubectl config use-context \"$CI_PROJECT_PATH:#{::Gitlab::AgentFleet::Cluster::FLEET_AGENT}\"",
            "timeout 600 sh -c 'until kubectl -n \"$FLEET_NAMESPACE\" get gitrepositories > /dev/null 2>&1; do sleep 10; done'",
            'kubectl -n "$FLEET_NAMESPACE" create secret generic sops-age --from-literal=age.agekey="$SOPS_AGE_KEY" ' \
              '--dry-run=client -o yaml | kubectl apply -f -',
            'kubectl -n "$FLEET_NAMESPACE" create secret generic flux-read --from-literal=username="$FLEET_READ_USER" ' \
              '--from-literal=password="$FLEET_READ_TOKEN" --dry-run=client -o yaml | kubectl apply -f -',
            'kubectl -n "$FLEET_NAMESPACE" create secret generic agents-read --from-literal=username="$AGENTS_READ_USER" ' \
              '--from-literal=password="$AGENTS_READ_TOKEN" --dry-run=client -o yaml | kubectl apply -f -',
            'kubectl -n "$FLEET_NAMESPACE" apply -f flux.yaml',
            "timeout 600 sh -c 'until kubectl -n \"gitlab-$FLEET_NAMESPACE\" rollout status deploy/gitlab-viewer; do sleep 5; done'"
          ]
        })
      end

      def flux_objects
        repository = {
          'apiVersion' => 'source.toolkit.fluxcd.io/v1', 'kind' => 'GitRepository',
          'metadata' => { 'name' => 'flux-repo' },
          'spec' => { 'interval' => '1m', 'url' => fleet.fleet_project.http_url_to_repo,
                      'ref' => { 'branch' => 'main' }, 'secretRef' => { 'name' => 'flux-read' } }
        }
        kustomization = {
          'apiVersion' => 'kustomize.toolkit.fluxcd.io/v1', 'kind' => 'Kustomization',
          'metadata' => { 'name' => 'flux-repo' },
          'spec' => { 'interval' => '5m', 'path' => "./instances/#{instance}", 'prune' => true,
                      'serviceAccountName' => 'flux', 'targetNamespace' => namespace,
                      'sourceRef' => { 'kind' => 'GitRepository', 'name' => 'flux-repo' },
                      'decryption' => { 'provider' => 'sops', 'secretRef' => { 'name' => 'sops-age' } } }
        }
        yaml(repository) + yaml(kustomization)
      end

      def sops_rules
        yaml('creation_rules' => [{
          'path_regex' => '.*\.sops\.yaml$', 'encrypted_regex' => '^(data|stringData)$', 'age' => public_key
        }])
      end

      def claude_secret
        secret('claude-tokens', 'claude' => { 'tokens' => [fleet.token].compact })
      end

      def backup_secret
        secret('backup-token', 'backup' => { 'enabled' => true,
          'remoteUrl' => fleet.data_project.http_url_to_repo, 'token' => backup_token })
      end

      def secret(name, values)
        yaml('apiVersion' => 'v1', 'kind' => 'Secret',
          'metadata' => { 'name' => name, 'namespace' => namespace },
          'type' => 'Opaque', 'stringData' => { 'values.yaml' => yaml(values) })
      end

      def sources
        chart = {
          'apiVersion' => 'source.toolkit.fluxcd.io/v1', 'kind' => 'GitRepository',
          'metadata' => { 'name' => 'agent-claude-chart' },
          'spec' => { 'interval' => '5m', 'url' => CHART_URL, 'ref' => { 'branch' => 'main' },
                      'ignore' => "/*\n!/chart\n" }
        }
        agents = {
          'apiVersion' => 'source.toolkit.fluxcd.io/v1', 'kind' => 'GitRepository',
          'metadata' => { 'name' => 'agents' },
          'spec' => { 'interval' => '1m', 'url' => fleet.agents_project.http_url_to_repo,
                      'ref' => { 'branch' => 'main' }, 'secretRef' => { 'name' => 'agents-read' } }
        }
        yaml(chart) + yaml(agents)
      end

      def agent_configs
        yaml('apiVersion' => 'kustomize.toolkit.fluxcd.io/v1', 'kind' => 'Kustomization',
          'metadata' => { 'name' => 'agent-config-hello-world' },
          'spec' => { 'interval' => '5m', 'sourceRef' => { 'kind' => 'GitRepository', 'name' => 'agents' },
                      'path' => './hello-world', 'prune' => true, 'targetNamespace' => namespace })
      end

      def defaults
        values = yaml('instance' => instance, 'timezone' => 'UTC', 'model' => 'haiku',
          'storage' => { 'className' => 'shared', 'size' => '1Gi' })
        yaml('apiVersion' => 'v1', 'kind' => 'ConfigMap', 'metadata' => { 'name' => 'instance-defaults' },
          'data' => { 'values.yaml' => values })
      end

      def hello_world_release
        yaml('apiVersion' => 'helm.toolkit.fluxcd.io/v2', 'kind' => 'HelmRelease',
          'metadata' => { 'name' => "hello-world-#{instance}" },
          'spec' => {
            'interval' => '5m',
            'chart' => { 'spec' => { 'chart' => './chart/agent-claude',
                                     'sourceRef' => { 'kind' => 'GitRepository', 'name' => 'agent-claude-chart' } } },
            'valuesFrom' => [
              { 'kind' => 'ConfigMap', 'name' => 'instance-defaults', 'valuesKey' => 'values.yaml' },
              { 'kind' => 'Secret', 'name' => 'claude-tokens', 'valuesKey' => 'values.yaml' },
              { 'kind' => 'Secret', 'name' => 'backup-token', 'valuesKey' => 'values.yaml' }
            ],
            'values' => { 'enabled' => true, 'agent' => 'hello-world',
                          'config' => { 'existingConfigMap' => 'agent-config-hello-world' } }
          })
      end

      def yaml(data)
        data.to_yaml
      end

      def hello_world_bible
        <<~TEXT
          # Hello world

          You check that agents can run on this machine. When you run, write one line saying so in your notes and stop.
        TEXT
      end

      def agents_readme
        <<~TEXT
          # agents

          The catalogue of the agents of this group: how each one behaves. Which of them runs, where and with which
          model, is in the project `agents-fleet`.

          ## Add an agent

          Claude Code, opened on this project, has the skill `create-agent` for this.

          1. Create a folder named after the agent, with a `bible.md`: its rules, given to every run.
          2. Add a `kustomization.yaml` which builds the ConfigMap `agent-config-<agent>` from these files, as in
             `hello-world`.
          3. In `agents-fleet`, add the agent to the instance which has to run it.
        TEXT
      end

      def create_agent_skill
        <<~TEXT
          ---
          name: create-agent
          description: Add an agent to the catalogue of this group and, when asked, run it on an instance of the fleet.
          ---

          # Create an agent

          An agent is a folder of this project, and it runs only where the project `agents-fleet` says so. Ask what the
          agent does, when it runs and what it may touch, before writing anything.

          ## In this project

          1. Choose a name in lower case, with digits and hyphens only.
          2. Create `<agent>/bible.md`: what it is for, what it does on each run, what it must never do, and where it
             writes what it did. It is given to every run.
          3. Create `<agent>/kustomization.yaml`:

             ```yaml
             apiVersion: kustomize.config.k8s.io/v1beta1
             kind: Kustomization
             generatorOptions:
               disableNameSuffixHash: true
             configMapGenerator:
               - name: agent-config-<agent>
                 files:
                   - bible.md
             ```

             Add `prompt.md`, the message of each run, and `mcp.json`, its MCP servers, to `files` when the agent has
             them. Never write a token, a password or a key in this project.

          ## In the project `agents-fleet`

          For the instance which has to run it, under `instances/<instance>/`:

          1. Copy `agents/hello-world.yaml` to `agents/<agent>.yaml` and replace `hello-world` with the name of the
             agent. Set `interval`, in seconds, and `model` under `values` when they differ from `defaults.yaml`.
          2. Add a `Kustomization` for `./<agent>` to `agent-configs.yaml`, like the one of `hello-world`.
          3. Add `agents/<agent>.yaml` to the resources of `kustomization.yaml`.

          Propose each change as a merge request: `main` of both projects is for maintainers.
        TEXT
      end

      def data_readme
        <<~TEXT
          # agents-data

          The state of the agents, one branch for each agent and instance, `<agent>/<instance>`. It is written by the
          backup of the agents, not by hand: a second container copies `/agent/data` here every five minutes, and an
          agent which starts with an empty volume takes it back from its branch.

          It writes with the access token `agents-backup` of this project, which expires after one year. Make a new one
          before, and put it in `secrets/backup.sops.yaml` of `agents-fleet`.
        TEXT
      end

      def fleet_readme
        <<~TEXT
          # agents-fleet

          Which agent runs on which machine, with which model and which secrets. One folder for each instance under
          `instances/`. This instance is `#{instance}`.

          ## An agent on an instance

          `instances/#{instance}/agents/<agent>.yaml` is a Flux `HelmRelease` of the chart `agent-claude`. Set
          `enabled: false` to stop it, `model` to change its model. Add the file to `kustomization.yaml`.

          ## Secrets

          The files `*.sops.yaml` are encrypted with [SOPS](https://github.com/getsops/sops) for the key of this fleet.
          The maintainers of this project find it in Settings > CI/CD > Variables, `SOPS_AGE_KEY`.

          To give or change a Claude token, made with `claude setup-token`:

          ```bash
          read -rs SOPS_AGE_KEY && export SOPS_AGE_KEY
          sops instances/#{instance}/secrets/claude.sops.yaml
          ```

          Never commit a key, nor a secret which is not encrypted.

          ## Deployment

          The job `flux` of `.gitlab-ci.yml` registers this project in the Flux of the namespace of the fleet,
          through the GitLab agent `fleet`. Flux then follows `main`: a merged change is applied without a new job.

          ## What runs

          Operate > Environments > `production` shows the pods, their logs and the state of Flux. It reads through the
          GitLab agent `viewer`, which changes nothing and reads no secret, for the developers of this project. The
          agent `fleet`, which has the rights to deploy, is for the pipelines of the protected branches only.
        TEXT
      end

      def fleet_agent_config
        <<~TEXT
          ci_access:
            projects:
              - id: #{fleet.fleet_project.full_path}
                protected_branches_only: true
        TEXT
      end

      def viewer_agent_config
        <<~TEXT
          user_access:
            projects:
              - id: #{fleet.fleet_project.full_path}
        TEXT
      end
    end
  end
end
