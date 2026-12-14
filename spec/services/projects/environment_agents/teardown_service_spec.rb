# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::TeardownService, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:project) { create(:project) }
  let_it_be(:user) { create(:admin) }

  let(:agent_name) { "p#{project.id}-production" }
  let!(:agent) { create(:cluster_agent, project: platform, name: agent_name) }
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
      expect(platform.cluster_agents.find_by_name(agent_name)).to be_present
      expect(record.reload).to be_status_pending
      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'suspend',
        'ENV_AGENT_NAMESPACE' => agent_name)
    end
  end

  describe 'delete' do
    it 'removes the agent, its row and triggers the delete pipeline' do
      service('delete').execute

      expect(platform.cluster_agents.find_by_name(agent_name)).to be_nil
      expect(Projects::EnvironmentAgent.find_by_id(record.id)).to be_nil
      expect(last_pipeline_variables).to include('ENV_AGENT_ACTION' => 'delete')
      expect(last_pipeline_variables).not_to have_key('ENV_AGENT_PURGE')
    end

    it 'asks to purge the namespace only when configured' do
      stub_env('K8S_PURGE_ON_DELETE', 'true')

      service('delete').execute

      expect(last_pipeline_variables).to include('ENV_AGENT_PURGE' => 'true')
    end

    it 'does nothing without a platform project' do
      allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

      expect { service('delete').execute }.not_to change { Projects::EnvironmentAgent.count }
    end
  end

  describe '.delete_all_for_project' do
    it 'deletes the agents of the project and leaves the other projects alone' do
      other = create(:cluster_agent, project: platform, name: "p#{project.id}0-production")
      create(:cluster_agent, project: platform, name: "p#{project.id}-review-x")
      allow(described_class).to receive(:new).and_wrap_original do |original, **args|
        original.call(**args, user: user)
      end

      described_class.delete_all_for_project(project.id)

      expect(platform.cluster_agents.pluck(:name)).to contain_exactly(other.name)
    end
  end
end
