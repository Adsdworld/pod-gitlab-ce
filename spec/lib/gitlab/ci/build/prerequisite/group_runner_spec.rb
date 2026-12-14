# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Ci::Build::Prerequisite::GroupRunner, feature_category: :continuous_delivery do
  let_it_be(:platform) { create(:project) }
  let_it_be(:group) { create(:group) }
  let_it_be(:project) { create(:project, namespace: group) }

  let(:build) { create(:ci_build, project: project) }

  subject(:prerequisite) { described_class.new(build) }

  before do
    stub_env('CI_GROUP_RUNNERS', 'true')
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(prerequisite).to receive(:sleep)
  end

  describe '#unmet?' do
    it 'is unmet without a ready runner for the group' do
      expect(prerequisite).to be_unmet
    end

    it 'is met once the runner of the group is ready' do
      create(:namespace_ci_runner, namespace: group, status: :ready)

      expect(prerequisite).not_to be_unmet
    end

    it 'is met when the group runners are off' do
      stub_env('CI_GROUP_RUNNERS', nil)

      expect(prerequisite).not_to be_unmet
    end

    it 'is met for a project of a user namespace' do
      build = create(:ci_build, project: create(:project, namespace: create(:user).namespace))

      expect(described_class.new(build)).not_to be_unmet
    end

    it 'is met for the platform project itself' do
      build = create(:ci_build, project: platform)

      expect(described_class.new(build)).not_to be_unmet
    end
  end

  describe '#complete!' do
    it 'makes the row of the group and waits for the runner' do
      allow_next_instance_of(Namespaces::CiRunners::ProvisionService) do |service|
        allow(service).to receive(:execute).and_return(Namespaces::CiRunners::ProvisionService::Result.new(state: :ready))
      end

      prerequisite.complete!

      expect(Namespaces::CiRunner.find_by(namespace_id: group.id)).to be_present
    end

    it 'fails with the reason in the log when the runner is not ready in time' do
      stub_const("#{described_class}::WAIT_SECONDS", 0)
      allow_next_instance_of(Namespaces::CiRunners::ProvisionService) do |service|
        allow(service).to receive(:execute)
          .and_return(Namespaces::CiRunners::ProvisionService::Result.new(state: :waiting))
      end

      expect { prerequisite.complete! }.to raise_error(/runner of the group .* is not ready/)
      expect(build.trace.raw).to include('is not ready')
    end
  end
end
