# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::TeardownService, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:project) { create(:project, :repository) }
  let_it_be(:user) { create(:admin) }

  let(:agent_name) { "p#{project.id}-production" }
  let!(:agent) { create(:cluster_agent, project: project, name: agent_name) }
  let!(:record) do
    create(:project_environment_agent, project: project, environment_slug: 'production', cluster_agent: agent,
      status: :ready)
  end

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(Gitlab::Auth::CurrentUserMode).to receive(:bypass_session!).and_yield
  end

  def service(mode, name: agent_name)
    described_class.new(project_id: project.id, agent_name: name, mode: mode, user: user)
  end

  def last_pipeline_variables
    platform.ci_pipelines.last.variables.to_h { |variable| [variable.key, variable.value] }
  end

  it 'refuses an unknown mode' do
    expect { service('wipe') }.to raise_error(ArgumentError)
  end

  it 'refuses an agent that belongs to another project' do
    expect { service('delete', name: 'p999999-production') }.to raise_error(ArgumentError)
  end

  describe 'suspend' do
    it 'revokes the tokens, keeps the agent and triggers the suspend pipeline' do
      create(:cluster_agent_token, agent: agent)

      service('suspend').execute

      expect(agent.reload.agent_tokens.active).to be_empty
      expect(project.cluster_agents.find_by_name(agent_name)).to be_present
      expect(record.reload).to be_status_pending
      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'suspend',
        'ENV_AGENT_NAMESPACE' => agent_name)
    end
  end

  describe 'delete' do
    it 'leaves the configuration of the agent when nobody can push to the default branch' do
      path = ".gitlab/agents/#{agent_name}/config.yaml"
      project.repository.create_file(user, path, 'x', message: 'add', branch_name: project.default_branch)
      create(:protected_branch, :no_one_can_push, project: project, name: project.default_branch)

      service('delete').execute

      expect(project.repository.blob_at(project.default_branch, path)).to be_present
      expect(project.cluster_agents.find_by_name(agent_name)).to be_nil
    end

    it 'removes the agent, its row and triggers the delete pipeline' do
      service('delete').execute

      expect(project.cluster_agents.find_by_name(agent_name)).to be_nil
      expect(Projects::EnvironmentAgent.find_by_id(record.id)).to be_nil
      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'delete')
      expect(last_pipeline_variables).not_to have_key('ENV_AGENT_PURGE')
    end

    it 'asks to delete the namespace of an environment which is not protected, that one only' do
      name = "p#{project.id}-review-arthur"

      service('delete', name: name).execute

      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'delete', 'ENV_AGENT_NAMESPACE' => name,
        'ENV_AGENT_PURGE' => 'true')
      expect(project.cluster_agents.find_by_name(agent_name)).to be_present
    end

    it 'keeps the namespace of a protected environment' do
      service('delete').execute

      expect(last_pipeline_variables).not_to have_key('ENV_AGENT_PURGE')
    end

    it 'keeps every namespace with K8S_PURGE_ON_DELETE=false' do
      stub_env('K8S_PURGE_ON_DELETE', 'false')

      service('delete', name: "p#{project.id}-review-arthur").execute

      expect(last_pipeline_variables).not_to have_key('ENV_AGENT_PURGE')
    end

    it 'does nothing without a platform project' do
      allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

      expect { service('delete').execute }.not_to change { Projects::EnvironmentAgent.count }
    end
  end

  describe '.delete_all_for_project' do
    it 'asks the platform to remove the namespaces of the project only' do
      described_class.delete_all_for_project(project.id)

      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'delete-project',
        'ENV_AGENT_PREFIX' => "p#{project.id}-")
    end

    it 'does nothing without a platform project' do
      allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

      expect { described_class.delete_all_for_project(project.id) }.not_to raise_error
    end
  end
end
