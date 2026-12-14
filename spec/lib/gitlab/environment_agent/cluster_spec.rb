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

  describe ".ensure_maintainer" do
    let_it_be(:platform) { create(:project) }
    let_it_be(:user) { create(:user) }

    it "makes the user a maintainer of the platform project, once" do
      2.times { described_class.ensure_maintainer(platform, user) }

      expect(platform.team.maintainers).to contain_exactly(user)
    end

    it "keeps a higher role" do
      platform.add_owner(user)

      described_class.ensure_maintainer(platform, user)

      expect(platform.team.owners).to include(user)
      expect(platform.team.maintainers).not_to include(user)
    end
  end
end
