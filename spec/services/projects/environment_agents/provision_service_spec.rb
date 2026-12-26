# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::ProvisionService, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:project) { create(:project, :repository) }
  let_it_be(:user) { create(:admin) }

  let(:environment) { create(:environment, project: project, name: 'production') }
  let(:record) { Projects::EnvironmentAgent.for_environment!(environment) }

  subject(:service) { described_class.new(record, user: user) }

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(Gitlab::Auth::CurrentUserMode).to receive(:bypass_session!).and_yield
  end

  it 'fails when there is no platform project' do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

    expect { service.execute }.to raise_error(described_class::Error, /platform project/)
  end

  it 'registers the agent in the project, commits its config there and triggers the platform pipeline' do
    expect { service.execute }.to change { project.cluster_agents.count }.by(1)

    expect(record.reload).to be_status_provisioning
    expect(record.cluster_agent.name).to eq("p#{project.id}-production")

    config = project.repository.blob_at(project.default_branch, ".gitlab/agents/#{record.agent_name}/config.yaml")
    expect(YAML.safe_load(config.data)).to eq(
      'ci_access' => { 'projects' => [{ 'id' => project.full_path, 'environments' => ['production'],
                                        'protected_branches_only' => true }] })
    expect(project.team.member?(user, Gitlab::Access::MAINTAINER)).to be(true)
    expect(platform.ci_pipelines.last.variables.map(&:key))
      .to include('ENV_AGENT_ACTION', 'ENV_AGENT_NAMESPACE', 'ENV_AGENT_NAME', 'ENV_AGENT_OWNER', 'ENV_AGENT_TOKEN')
  end

  it 'does not restrict the agent of an environment that is not protected' do
    record.update!(environment_slug: 'review-x')
    service.execute

    config = project.repository.blob_at(project.default_branch, ".gitlab/agents/#{record.agent_name}/config.yaml")
    expect(YAML.safe_load(config.data).dig('ci_access', 'projects', 0)).not_to have_key('protected_branches_only')
  end

  it 'authorizes the project to read the cluster through the agent, for the Kubernetes overview' do
    service.execute

    config = project.repository.blob_at(project.default_branch, ".gitlab/agents/#{record.agent_name}/config.yaml")
    expect(YAML.safe_load(config.data)['user_access']).to eq(
      'access_as' => { 'agent' => {} }, 'projects' => [{ 'id' => project.full_path }])
  end

  context 'when nobody can push to the default branch' do
    let(:path) { ".gitlab/agents/#{record.agent_name}/config.yaml" }

    before do
      create(:protected_branch, :no_one_can_push, project: project, name: project.default_branch)
    end

    it 'says which file to add' do
      expect { service.execute }.to raise_error(described_class::ProtectedBranchError, /#{Regexp.escape(path)}/)
    end

    it 'goes on when the file is there already' do
      text = Gitlab::EnvironmentAgent::Cluster.config_yaml(project_path: project.full_path,
        environment_slug: record.environment_slug)
      allow(project.repository).to receive(:blob_at).and_call_original
      allow(project.repository).to receive(:blob_at).with(project.default_branch, path)
        .and_return(instance_double(Blob, data: text))
      allow(record).to receive(:project).and_return(project)

      expect(service.execute.state).to eq(:waiting)
    end
  end

  it 'links the environment to its agent and namespace' do
    service.execute

    expect(environment.reload).to have_attributes(cluster_agent: record.reload.cluster_agent,
      kubernetes_namespace: record.namespace)
  end

  it 'leaves the environment alone when it uses another agent, chosen by its pipeline' do
    own = create(:cluster_agent, project: project)
    environment.update!(cluster_agent: own, kubernetes_namespace: 'fleet')

    service.execute

    expect(environment.reload).to have_attributes(cluster_agent: own, kubernetes_namespace: 'fleet')
  end

  it 'lists the group of the project for Caddy' do
    expect(::Gitlab::AppHosts).to receive(:add).with(project.root_ancestor.path.downcase).at_least(:once)

    service.execute
  end

  describe '#sync' do
    it 'links an environment and rewrites the configuration of an agent which runs already' do
      service.execute
      environment.update_columns(cluster_agent_id: nil, kubernetes_namespace: nil)
      path = ".gitlab/agents/#{record.agent_name}/config.yaml"
      project.repository.delete_file(user, path, message: 'drop', branch_name: project.default_branch)

      described_class.new(record.reload, user: user).sync

      expect(environment.reload.cluster_agent).to eq(record.cluster_agent)
      expect(project.repository.blob_at(project.default_branch, path)).to be_present
    end
  end

  context 'when provisioning' do
    before do
      service.execute
      record.reload
    end

    it 'waits while agentk is not connected' do
      expect(described_class.new(record, user: user).execute.state).to eq(:waiting)
      expect(record.reload).to be_status_provisioning
    end

    it 'becomes ready once agentk is connected' do
      allow(record.cluster_agent).to receive(:connected?).and_return(true)

      expect(described_class.new(record, user: user).execute.state).to eq(:ready)
      expect(record.reload).to be_status_ready
    end

    it 'goes back to pending after the timeout so that it is deployed again' do
      record.update_columns(updated_at: 11.minutes.ago)

      described_class.new(record, user: user).execute

      expect(record.reload).to be_status_pending
      expect(record.last_error).to be_present
    end
  end
end
