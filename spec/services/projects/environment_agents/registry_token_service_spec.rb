# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::RegistryTokenService, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:project) { create(:project, :repository) }
  let_it_be(:user) { create(:admin) }

  let(:environment) { create(:environment, project: project, name: 'production') }
  let(:record) { Projects::EnvironmentAgent.for_environment!(environment) }
  let(:name) { described_class.token_name(record.agent_name) }

  subject(:service) { described_class.new(record, user: user) }

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(Gitlab::Auth::CurrentUserMode).to receive(:bypass_session!).and_yield
  end

  describe '#issue' do
    it 'creates a deploy token which can only read the registry and expires' do
      credentials = service.issue

      token = project.deploy_tokens.find_by(name: name)
      expect(token).to have_attributes(read_registry: true, write_registry: false, read_repository: false)
      expect(token.expires_at).to be_between(29.days.from_now, 31.days.from_now)
      expect(credentials.password).to eq(token.token)
      expect(credentials.user).to eq(token.username)
    end

    it 'revokes the previous token' do
      first = service.issue
      old = project.deploy_tokens.find_by(username: first.user)

      service.issue

      expect(old.reload).to be_revoked
      expect(project.deploy_tokens.where(name: name).active.count).to eq(1)
    end
  end

  describe '.due?' do
    it 'is due without a token and when it expires soon, not otherwise' do
      expect(described_class.due?(record)).to be(true)

      service.issue
      expect(described_class.due?(record)).to be(false)

      project.deploy_tokens.find_by(name: name).update_columns(expires_at: 5.days.from_now)
      expect(described_class.due?(record)).to be(true)
    end
  end

  describe '#renew' do
    it 'triggers the registry action of the platform pipeline with the credentials' do
      service.renew

      variables = platform.ci_pipelines.last.variables.to_h { |variable| [variable.key, variable.value] }
      expect(variables).to include('ENV_AGENT_ACTION' => 'registry', 'ENV_AGENT_NAMESPACE' => record.namespace)
      expect(variables).to include('ENV_AGENT_REGISTRY', 'ENV_AGENT_REGISTRY_USER', 'ENV_AGENT_REGISTRY_TOKEN')
    end
  end

  describe '#revoke' do
    it 'revokes the token of the environment' do
      service.issue

      service.revoke

      expect(project.deploy_tokens.where(name: name).active).to be_empty
    end
  end
end
