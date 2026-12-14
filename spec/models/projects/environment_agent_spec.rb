# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgent, feature_category: :groups_and_projects do
  let_it_be(:project) { create(:project) }
  let_it_be(:environment) { create(:environment, project: project, name: 'production') }

  describe '.for_environment!' do
    it 'creates a pending row named after the project and the environment, once' do
      record = described_class.for_environment!(environment)

      expect(record).to be_status_pending
      expect(record.namespace).to eq("p#{project.id}-production")
      expect(described_class.for_environment!(environment)).to eq(record)
    end
  end

  describe 'hooks' do
    let!(:record) { described_class.for_environment!(environment) }

    it 'suspends the agent when the environment stops' do
      expect(Projects::EnvironmentAgents::TeardownWorker)
        .to receive(:perform_async).with(project.id, record.agent_name, 'suspend')

      environment.stop!
    end

    it 'deletes the agent when the environment is deleted' do
      environment.stop!

      expect(Projects::EnvironmentAgents::TeardownWorker)
        .to receive(:perform_async).with(project.id, record.agent_name, 'delete')

      Environments::DestroyService.new(project, project.first_owner).unsafe_execute!(environment)
    end

    it 'does nothing for an environment without an agent' do
      other = create(:environment, project: project, name: 'staging')

      expect(Projects::EnvironmentAgents::TeardownWorker).not_to receive(:perform_async)

      other.stop!
    end
  end
end
