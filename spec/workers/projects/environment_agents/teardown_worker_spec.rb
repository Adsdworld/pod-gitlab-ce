# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::TeardownWorker, feature_category: :groups_and_projects do
  it_behaves_like 'an idempotent worker' do
    let(:job_args) { [1, 'p1-production', 'suspend'] }

    before do
      allow_next_instance_of(Projects::EnvironmentAgents::TeardownService) do |service|
        allow(service).to receive(:execute)
      end
    end
  end

  it 'delegates to the service' do
    service = instance_double(Projects::EnvironmentAgents::TeardownService, execute: nil)
    expect(Projects::EnvironmentAgents::TeardownService).to receive(:new)
      .with(project_id: 1, agent_name: 'p1-production', mode: 'delete').and_return(service)

    described_class.new.perform(1, 'p1-production', 'delete')
  end
end
