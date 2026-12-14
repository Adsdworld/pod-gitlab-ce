# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::GroupRunner, feature_category: :groups_and_projects do
  describe '.enabled?' do
    it 'is on unless CI_GROUP_RUNNERS is false' do
      stub_env('CI_GROUP_RUNNERS', nil)
      expect(described_class).to be_enabled

      stub_env('CI_GROUP_RUNNERS', 'false')
      expect(described_class).not_to be_enabled
    end
  end

  describe 'names' do
    it 'comes from the id of the group' do
      expect(described_class.namespace(12)).to eq('ci-g12')
      expect(described_class.manager_name(12)).to eq('runner-g12')
    end

    it 'refuses anything but an id' do
      expect { described_class.namespace('12; drop') }.to raise_error(ArgumentError)
    end
  end

  describe 'limits' do
    it 'has defaults' do
      %w[CI_RUNNER_CONCURRENCY CI_QUOTA_PODS CI_QUOTA_CPU CI_QUOTA_MEMORY].each { |name| stub_env(name, nil) }

      expect([described_class.concurrency, described_class.quota_pods, described_class.quota_cpu,
        described_class.quota_memory]).to eq([2, 6, '2', '4Gi'])
    end

    it 'reads them from the environment and ignores a value which is not a positive number' do
      stub_env('CI_RUNNER_CONCURRENCY', '4')
      stub_env('CI_QUOTA_PODS', 'many')
      stub_env('CI_QUOTA_CPU', '500m')

      expect([described_class.concurrency, described_class.quota_pods, described_class.quota_cpu])
        .to eq([4, 6, '500m'])
    end
  end

  describe '.pipeline_variables' do
    it 'gives everything the platform job needs to make the runner' do
      vars = described_class.pipeline_variables(action: 'apply', group_id: 3, token: 'glrt-x')

      expect(vars).to include(GROUP_RUNNER_ACTION: 'apply', GROUP_RUNNER_GROUP: '3', GROUP_RUNNER_TOKEN: 'glrt-x')
      expect(vars.keys).to include(:GROUP_RUNNER_CONCURRENCY, :GROUP_RUNNER_QUOTA_PODS, :GROUP_RUNNER_QUOTA_CPU,
        :GROUP_RUNNER_QUOTA_MEMORY, :GROUP_RUNNER_IMAGE)
    end

    it 'only needs the group to remove it' do
      expect(described_class.pipeline_variables(action: 'delete', group_id: 3))
        .to eq(GROUP_RUNNER_ACTION: 'delete', GROUP_RUNNER_GROUP: '3')
    end
  end
end
