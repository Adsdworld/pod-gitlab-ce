# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::CiRunner, feature_category: :groups_and_projects do
  let_it_be(:group) { create(:group) }

  describe '.for_group!' do
    it 'makes the row of the group as pending, once' do
      record = described_class.for_group!(group)

      expect(record).to be_status_pending
      expect(record.kube_namespace).to eq("ci-g#{group.id}")
      expect(described_class.for_group!(group)).to eq(record)
    end
  end

  it 'has one row for each group' do
    create(:namespace_ci_runner, namespace: group)

    expect(build(:namespace_ci_runner, namespace: group)).not_to be_valid
  end

  describe '#runner' do
    it 'is nil until the runner is made' do
      expect(create(:namespace_ci_runner, namespace: create(:group)).runner).to be_nil
    end

    it 'finds the runner by its id' do
      runner = create(:ci_runner, :group, groups: [group])

      expect(build(:namespace_ci_runner, namespace: group, runner_id: runner.id).runner).to eq(runner)
    end
  end
end
