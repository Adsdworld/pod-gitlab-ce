# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Labels::AddDefaultLabelsService, feature_category: :team_planning do
  let_it_be_with_reload(:group) { create(:group) }

  subject(:execute) { described_class.new(group).execute }

  before do
    stub_env('DEFAULT_LABELS', 'priorité::haute, type::bug,rust')
  end

  it 'creates the labels of the list' do
    execute

    expect(group.labels.pluck(:title)).to contain_exactly('priorité::haute', 'type::bug', 'rust')
  end

  it 'does not bring back a removed label' do
    create(:group_label, group: group, title: 'rust')

    expect { execute }.not_to change { group.labels.count }
  end

  it 'does nothing with an empty list' do
    stub_env('DEFAULT_LABELS', '')

    expect { execute }.not_to change { group.labels.count }
  end
end
