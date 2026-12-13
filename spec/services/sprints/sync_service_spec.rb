# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Sprints::SyncService, feature_category: :planning_views do
  let_it_be(:group) { create(:group) }
  let_it_be(:project) { create(:project, group: group) }

  subject(:execute) { described_class.new(group).execute }

  before do
    stub_env('SPRINT_TIME_ZONE', 'Europe/Paris')
    stub_const('Gitlab::Sprint::HORIZON', 2.weeks)
    travel_to(Time.utc(2026, 12, 15, 12))
  end

  def sprint_milestone(title, start_date)
    create(:milestone, group: group, title: title, start_date: start_date, due_date: start_date + 6)
  end

  it 'creates the missing milestones once' do
    expect { execute }.to change { group.milestones.count }.by(3)
    expect { described_class.new(group).execute }.not_to change { group.milestones.count }
    expect(group.milestones.order(:start_date).pluck(:title)).to eq(%w[26.51 26.52 26.53])
  end

  it 'keeps the milestone which a project already has for a week' do
    create(:milestone, project: project, title: '26.51')

    execute

    expect(group.milestones.pluck(:title)).to contain_exactly('26.52', '26.53')
  end

  it 'moves the open issues of past weeks to the current one' do
    past = sprint_milestone('26.50', Date.new(2026, 12, 7))
    open_issue = create(:issue, project: project, milestone: past)
    closed_issue = create(:issue, :closed, project: project, milestone: past)

    execute

    expect(open_issue.reload.milestone.title).to eq('26.51')
    expect(open_issue.resource_milestone_events.count).to eq(1)
    expect(closed_issue.reload.milestone).to eq(past)
  end

  it 'leaves the other milestones alone' do
    release = create(:milestone, group: group, title: 'v1.0', due_date: Date.new(2026, 1, 1))
    issue = create(:issue, project: project, milestone: release)

    execute

    expect(issue.reload.milestone).to eq(release)
  end

  it 'renames the default boards' do
    board = create(:board, project: project, name: 'Development')
    other = create(:board, project: project, name: 'Releases')

    execute

    expect(board.reload.name).to eq('Sprint planning')
    expect(other.reload.name).to eq('Releases')
  end

  it 'does nothing without a time zone' do
    stub_env('SPRINT_TIME_ZONE', '')

    expect { execute }.not_to change { Milestone.count }
  end
end
