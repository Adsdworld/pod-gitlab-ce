# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::AgentFleet::Content, feature_category: :groups_and_projects do
  let(:agents_project) { build_stubbed(:project, path: 'agents') }
  let(:data_project) { build_stubbed(:project, path: 'agents-data') }
  let(:fleet) { instance_double(Namespaces::AgentFleet, agents_project: agents_project, data_project: data_project, token: 'tok') }

  subject(:content) { described_class.new(fleet: fleet, public_key: 'age1abc', backup_token: 'backup') }

  before do
    allow(Gitlab::AgentFleet::Keys).to receive(:encrypt) { |yaml, _key, **| "encrypted: #{yaml.hash}" }
  end

  describe '#files(:fleet_project)' do
    subject(:files) { content.files(:fleet_project) }

    it 'deploys from the repository, with GitLab CI' do
      expect(files.keys).to include('.gitlab-ci.yml', 'deploy.sh', '.sops.yaml', 'instances/default/defaults.yaml',
        'instances/default/agents/hello-world.yaml', 'instances/default/secrets/claude.sops.yaml')

      ci = YAML.safe_load(files['.gitlab-ci.yml'])
      expect(ci['deploy:production']).to include('environment' => { 'name' => 'production' })
      expect(ci['deploy:production']['rules']).to eq([{ 'if' => '$CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH' }])
      expect(ci['variables']['AGENTS_URL']).to eq(agents_project.http_url_to_repo)
    end

    it 'has nothing of the Flux mechanism, nor agents of its own' do
      expect(files.keys.grep(/flux|\.gitlab\/agents/)).to be_empty
      expect(files.values.join).not_to match(/HelmRelease|GitRepository|FLEET_NAMESPACE|flux-system/)
    end

    it 'asks SOPS to encrypt the values which hold a token' do
      expect(Gitlab::AgentFleet::Keys).to receive(:encrypt).with(anything, 'age1abc', regex: '^(claude|backup)$').twice

      files
      expect(YAML.safe_load(files['.sops.yaml'])['creation_rules'].first).to include('encrypted_regex' => '^(claude|backup)$')
    end

    it 'deploys every agent file with Helm and removes the releases which are not in the repository' do
      expect(files['deploy.sh']).to include('helm upgrade --install', 'sops decrypt', 'helm uninstall')
    end
  end
end
