# frozen_string_literal: true

module Gitlab
  module AgentFleet
    class Content
      CHART_URL = 'https://github.com/Adsdworld/container-agent-claude.git'
      IMAGE = 'alpine/k8s:1.34.1'
      ENVIRONMENT = 'production'
      # what SOPS encrypts in a secrets file named *.sops.yaml: the values of the chart which hold a secret
      SECRET_KEYS_REGEX = '^(claude|backup|secretEnv)$'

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

      # The deployment is in the repository, like for any project of an environment: .gitlab-ci.yml runs deploy.sh on the
      # default branch, through the agent that the platform creates for the environment production. Nothing in the
      # cluster follows the repository: a fleet which is imported elsewhere deploys with its first pipeline.
      def fleet_files
        root = "instances/#{instance}"
        {
          'README.md' => fleet_readme,
          '.gitlab-ci.yml' => fleet_pipeline,
          'deploy.sh' => deploy_script,
          '.sops.yaml' => sops_rules,
          "#{root}/defaults.yaml" => defaults,
          "#{root}/agents/hello-world.yaml" => hello_world_values,
          "#{root}/secrets/_all.yaml" => yaml(claude_values.merge(backup_values))
        }
      end

      def fleet_pipeline
        yaml(
          'default' => { 'tags' => ['container'] },
          'variables' => { 'CHART_URL' => CHART_URL, 'CHART_REF' => 'main',
                           'AGENTS_URL' => fleet.agents_project.http_url_to_repo },
          'stages' => %w[deploy],
          'deploy:production' => {
            'stage' => 'deploy',
            'image' => IMAGE,
            'environment' => { 'name' => ENVIRONMENT },
            'rules' => [{ 'if' => '$CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH' }],
            'script' => ['apk add --no-cache git sops', 'sh deploy.sh']
          })
      end

      def deploy_script
        <<~'SH'
          #!/bin/sh
          # Deploys every agent of every instance of this fleet into the namespace of the environment, then removes
          # the releases which are not in the repository any more. Needs the variables AGENTS_READ_USER, AGENTS_READ_TOKEN
          # (Settings > CI/CD > Variables), SOPS_AGE_KEY when a file of secrets is encrypted, and CHART_URL, CHART_REF,
          # AGENTS_URL (.gitlab-ci.yml).
          set -eu

          NS="p$CI_PROJECT_ID-$CI_ENVIRONMENT_SLUG"
          kubectl config use-context "$CI_PROJECT_PATH:$NS"

          work=$(mktemp -d)

          # The values files of the secrets of one name: secrets/<name>.yaml as it is, secrets/<name>.sops.yaml
          # decrypted. Prints the -f options for Helm; the paths have no space.
          secrets_of() {
            for file in "$1"secrets/"$2".yaml "$1"secrets/"$2".sops.yaml; do
              [ -f "$file" ] || continue
              case "$file" in
                *.sops.yaml)
                  plain="$work/$(printf %s "$file" | tr / _)"
                  sops decrypt "$file" > "$plain" || exit 1
                  file="$plain" ;;
              esac
              printf ' -f %s' "$file"
            done
          }

          git clone --quiet --depth 1 --branch "$CHART_REF" "$CHART_URL" "$work/chart"
          git clone --quiet --depth 1 "https://$AGENTS_READ_USER:$AGENTS_READ_TOKEN@${AGENTS_URL#https://}" "$work/agents"

          expected=""
          for dir in instances/*/; do
            instance=$(basename "$dir")
            for file in "$dir"agents/*.yaml; do
              agent=$(basename "$file" .yaml)
              release="$agent-$instance"
              # the secrets of the whole instance, then the ones of this agent only
              values="$(secrets_of "$dir" _all)$(secrets_of "$dir" "$agent")"
              kubectl -n "$NS" apply -k "$work/agents/$agent"
              # shellcheck disable=SC2086
              helm upgrade --install "$release" "$work/chart/chart/agent-claude" -n "$NS" \
                -f "${dir}defaults.yaml" $values -f "$file" --wait --timeout 5m
              expected="$expected $release"
            done
          done

          for release in $(helm list -n "$NS" -q); do
            case " $expected " in
              *" $release "*) ;;
              *) helm uninstall "$release" -n "$NS" ;;
            esac
          done
        SH
      end

      def sops_rules
        yaml('creation_rules' => [{
          'path_regex' => '.*\.sops\.yaml$', 'encrypted_regex' => SECRET_KEYS_REGEX, 'age' => public_key
        }])
      end

      def claude_values
        { 'claude' => { 'tokens' => [fleet.token].compact } }
      end

      def backup_values
        { 'backup' => { 'enabled' => true, 'remoteUrl' => fleet.data_project.http_url_to_repo, 'token' => backup_token } }
      end

      def defaults
        yaml('instance' => instance, 'timezone' => 'UTC', 'model' => 'haiku',
          'storage' => { 'className' => 'shared', 'size' => '1Gi' })
      end

      # Values of the release of an agent: the chart is the same for all of them
      def hello_world_values
        yaml('enabled' => true, 'agent' => 'hello-world',
          'config' => { 'existingConfigMap' => 'agent-config-hello-world' })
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
          3. In `agents-fleet`, add the file of the agent to the instance which has to run it.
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
             agent (its `agent:` value and the ConfigMap `agent-config-<agent>`). Set `model` when it differs from
             `defaults.yaml`.
          2. Nothing else: the pipeline installs every file of `agents/`.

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
          before, and put it in `secrets/_all.yaml` of `agents-fleet`.
        TEXT
      end

      def fleet_readme
        <<~TEXT
          # agents-fleet

          Which agent runs on which machine, with which model and which secrets. One folder for each instance under
          `instances/`. This instance is `#{instance}`.

          ## An agent on an instance

          `instances/#{instance}/agents/<agent>.yaml` holds the values of the release of the chart `agent-claude` for that
          agent. Set `enabled: false` to stop it, `model` to change its model. The file name is the name of the agent,
          which is a folder of the project `agents`.

          ## Environment and secrets of an agent

          The agents read their configuration from environment variables, the same ones their `mcp.json` and their
          scripts use (`ARR_MCP_URL`, `RADARR_API_KEY`, ...). Each agent has its own.

          - What is not secret goes in the file of the agent, `instances/#{instance}/agents/<agent>.yaml`, under `env`:

            ```yaml
            env:
              RADARR_URL: http://radarr.lan:7878
              TZ_REPORT: Europe/Paris
            ```

          - What is secret goes in `instances/#{instance}/secrets/<agent>.yaml`, which only that agent receives, under
            `secretEnv`, the Claude tokens under `claude.tokens` (a list, the chart accepts several):

            ```yaml
            claude:
              tokens: [token-one, token-two]
            secretEnv:
              RADARR_API_KEY: "..."
              GITLAB_TOKEN: "..."
            ```

          - `instances/#{instance}/secrets/_all.yaml` is for the whole instance: every agent of it receives it. It holds
            the Claude token of the fleet and the access to the backup.

          Secrets are in clear: this project is private, and only its maintainers read it, as for the variables of the
          project. A file which has to be encrypted is named `<name>.sops.yaml` (`secrets/<agent>.sops.yaml`): it is
          encrypted with [SOPS](https://github.com/getsops/sops) for the key of this fleet, `SOPS_AGE_KEY` in Settings >
          CI/CD > Variables, only for the keys `claude`, `backup` and `secretEnv`:

          ```bash
          read -rs SOPS_AGE_KEY && export SOPS_AGE_KEY
          sops instances/#{instance}/secrets/<agent>.sops.yaml
          ```

          A token which was committed stays in the history: when one leaks, make a new one.

          ## Deployment

          The job `deploy:production` of `.gitlab-ci.yml` runs `deploy.sh` at each merge into `main`: it installs the
          agents of every instance with Helm, and removes the ones which are not in the repository any more. The agent
          of the environment `production`, which GitLab creates with the first deployment, gives it the rights of the
          namespace `p<project id>-production` only. Nothing in the cluster follows this repository: to apply a change,
          merge it. The variables `SOPS_AGE_KEY`, `AGENTS_READ_USER` and `AGENTS_READ_TOKEN` of the project are the only
          thing to set again when the project is imported into another group.

          ## What runs

          Operate > Environments > `production` shows the pods and their logs, for the developers of this project.
        TEXT
      end
    end
  end
end
