# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::EnvironmentAgent::Cluster, feature_category: :groups_and_projects do
  describe '.max_environments' do
    it 'defaults to 10' do
      expect(described_class.max_environments).to eq(10)
    end

    it 'reads K8S_MAX_ENVIRONMENTS' do
      stub_env('K8S_MAX_ENVIRONMENTS', '3')

      expect(described_class.max_environments).to eq(3)
    end

    it 'ignores a value that is not a positive integer' do
      %w[0 -2 many].each do |value|
        stub_env('K8S_MAX_ENVIRONMENTS', value)

        expect(described_class.max_environments).to eq(10)
      end
    end
  end

  describe ".service_user" do
    it "is the owner of the platform project, not a bot" do
      platform = create(:project)

      expect(described_class.service_user(platform)).to eq(platform.first_owner)
      expect(described_class.service_user(platform)).not_to be_bot
    end
  end
end
