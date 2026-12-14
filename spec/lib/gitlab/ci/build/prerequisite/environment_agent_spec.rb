# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Ci::Build::Prerequisite::EnvironmentAgent, feature_category: :continuous_delivery do
  let_it_be(:platform) { create(:project) }
  let_it_be(:project) { create(:project, :repository) }
  let_it_be(:environment) { create(:environment, project: project, name: 'production') }

  let(:build) { create(:ci_build, project: project, environment: 'production') }

  subject(:prerequisite) { described_class.new(build) }

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(prerequisite).to receive(:sleep)
  end

  describe '#unmet?' do
    it 'is unmet for a deployment job without a ready agent' do
      expect(prerequisite).to be_unmet
    end

    it 'is met once the agent is ready' do
      create(:project_environment_agent, project: project, environment_slug: environment.slug, status: :ready)

      expect(prerequisite).not_to be_unmet
    end

    it 'is met for a job without an environment' do
      expect(described_class.new(create(:ci_build, project: project))).not_to be_unmet
    end

    it 'is met for a job that stops the environment' do
      stop = create(:ci_build, project: project, environment: 'production', options: { environment: { action: 'stop' } })

      expect(described_class.new(stop)).not_to be_unmet
    end

    it 'never holds the jobs of the platform project itself' do
      expect(described_class.new(create(:ci_build, project: platform, environment: 'production'))).not_to be_unmet
    end

    it 'is met when there is no platform project' do
      allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

      expect(prerequisite).not_to be_unmet
    end

    it 'is met when disabled by K8S_ENVIRONMENT_AGENTS=false' do
      stub_env('K8S_ENVIRONMENT_AGENTS', 'false')

      expect(prerequisite).not_to be_unmet
    end
  end

  describe '#complete!' do
    let(:waiting) { Projects::EnvironmentAgents::ProvisionService::Result.new(state: :waiting) }
    let(:ready) { Projects::EnvironmentAgents::ProvisionService::Result.new(state: :ready) }

    it 'creates the record and provisions until the agent is ready' do
      service = instance_double(Projects::EnvironmentAgents::ProvisionService)
      allow(Projects::EnvironmentAgents::ProvisionService).to receive(:new).and_return(service)
      allow(service).to receive(:execute).and_return(waiting, ready)

      expect { prerequisite.complete! }.to change { Projects::EnvironmentAgent.count }.by(1)
      expect(service).to have_received(:execute).twice
    end

    it 'raises when the agent is still not ready at the deadline' do
      stub_const("#{described_class}::WAIT_SECONDS", 0)
      service = instance_double(Projects::EnvironmentAgents::ProvisionService, execute: waiting)
      allow(Projects::EnvironmentAgents::ProvisionService).to receive(:new).and_return(service)

      expect { prerequisite.complete! }.to raise_error(/is not ready/)
    end

    it 'puts a failed agent back to pending' do
      record = create(:project_environment_agent, project: project, environment_slug: environment.slug,
        status: :failed)
      service = instance_double(Projects::EnvironmentAgents::ProvisionService, execute: ready)
      allow(Projects::EnvironmentAgents::ProvisionService).to receive(:new).and_return(service)

      prerequisite.complete!

      expect(record.reload).to be_status_pending
    end
  end
end
