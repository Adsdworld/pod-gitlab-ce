# frozen_string_literal: true

module Gitlab
  module AgentFleet
    class Content
      CHART_URL = 'https://github.com/Adsdworld/container-agent-claude.git'

      def initialize(fleet:, public_key:)
        @fleet = fleet
        @public_key = public_key
      end

      def files(project)
        case project
        when :agents_project then agents
        when :data_project then { 'README.md' => data_readme }
        when :fleet_project then fleet_files
        end
      end

      private

      attr_reader :fleet, :public_key

      def instance
        ENV['POD_AGENT_INSTANCE'].presence || 'default'
      end

      def agents
        {
          'README.md' => agents_readme,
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
          '.sops.yaml' => sops_rules,
          "#{root}/kustomization.yaml" => yaml(
            'apiVersion' => 'kustomize.config.k8s.io/v1beta1', 'kind' => 'Kustomization',
            'resources' => %w[sources.yaml agent-configs.yaml defaults.yaml secrets/claude.sops.yaml
              agents/hello-world.yaml]),
          "#{root}/sources.yaml" => sources,
          "#{root}/agent-configs.yaml" => agent_configs,
          "#{root}/defaults.yaml" => defaults,
          "#{root}/agents/hello-world.yaml" => hello_world_release,
          "#{root}/secrets/claude.sops.yaml" => ::Gitlab::AgentFleet::Keys.encrypt(claude_secret, public_key)
        }
      end

      def sops_rules
        yaml('creation_rules' => [{
          'path_regex' => '.*\.sops\.yaml$', 'encrypted_regex' => '^(data|stringData)$', 'age' => public_key
        }])
      end

      def claude_secret
        values = yaml('claude' => { 'tokens' => [fleet.token].compact })
        yaml('apiVersion' => 'v1', 'kind' => 'Secret', 'metadata' => { 'name' => 'claude-tokens' },
          'type' => 'Opaque', 'stringData' => { 'values.yaml' => values })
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
                      'path' => './hello-world', 'prune' => true })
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
              { 'kind' => 'Secret', 'name' => 'claude-tokens', 'valuesKey' => 'values.yaml' }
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

          1. Create a folder named after the agent, with a `bible.md`: its rules, given to every run.
          2. Add a `kustomization.yaml` which builds the ConfigMap `agent-config-<agent>` from these files, as in
             `hello-world`.
          3. In `agents-fleet`, add the agent to the instance which has to run it.
        TEXT
      end

      def data_readme
        <<~TEXT
          # agents-data

          The state of the agents, one branch for each agent and instance, `<agent>/<instance>`. It is written by the
          backup of the agents, not by hand.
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
        TEXT
      end
    end
  end
end
