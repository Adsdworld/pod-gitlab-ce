# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::AgentFleet::Content, feature_category: :groups_and_projects do
  let(:agents_project) { build_stubbed(:project, path: 'agents') }
  let(:data_project) { build_stubbed(:project, path: 'agents-data') }
  let(:fleet) { instance_double(Namespaces::AgentFleet, agents_project: agents_project, data_project: data_project, token: 'tok') }

  subject(:content) { described_class.new(fleet: fleet, public_key: 'age1abc', backup_token: 'backup') }

  describe '#files(:fleet_project)' do
    subject(:files) { content.files(:fleet_project) }

    it 'deploys from the repository, with GitLab CI' do
      expect(files.keys).to include('.gitlab-ci.yml', 'deploy.sh', '.sops.yaml', 'instances/default/defaults.yaml',
        'instances/default/agents/hello-world.yaml', 'instances/default/secrets/_all.yaml')

      ci = YAML.safe_load(files['.gitlab-ci.yml'])
      expect(ci).not_to have_key('default')
      expect(ci['deploy:production']).to include('environment' => { 'name' => 'production' })
      expect(ci['deploy:production']['rules']).to eq([{ 'if' => '$CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH' }])
      expect(ci['variables']['AGENTS_URL']).to eq(agents_project.http_url_to_repo)
    end

    it 'has nothing of the Flux mechanism, nor agents of its own' do
      expect(files.keys.grep(/flux|\.gitlab\/agents/)).to be_empty
      expect(files.values.join).not_to match(/HelmRelease|GitRepository|FLEET_NAMESPACE|flux-system/)
    end

    it 'writes the secrets of the instance in clear, for every agent' do
      expect(YAML.safe_load(files['instances/default/secrets/_all.yaml'])).to eq(
        'claude' => { 'tokens' => ['tok'] },
        'backup' => { 'enabled' => true, 'remoteUrl' => data_project.http_url_to_repo, 'token' => 'backup' })
    end

    it 'lets a file be encrypted with SOPS, for the values which hold a secret' do
      rule = YAML.safe_load(files['.sops.yaml'])['creation_rules'].first

      expect(rule).to include('path_regex' => '.*\.sops\.yaml$', 'encrypted_regex' => '^(claude|backup|secretEnv)$')
    end

    it 'deploys every agent with the secrets of the instance and its own, and removes the other releases' do
      script = files['deploy.sh']

      expect(script).to include('helm upgrade --install', 'sops decrypt', 'helm uninstall',
        'secrets_of "$dir" _all', 'secrets_of "$dir" "$agent"')
    end

    it 'documents env and secretEnv' do
      expect(files['README.md']).to include('secretEnv', 'secrets/<agent>.yaml', 'secrets/_all.yaml')
    end
  end
end
