# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::CiRunners::ProvisionService, feature_category: :groups_and_projects do
  let_it_be(:platform) { create(:project, :repository) }
  let_it_be(:group) { create(:group) }
  let_it_be(:user) { create(:admin) }

  let(:record) { Namespaces::CiRunner.for_group!(group) }

  subject(:service) { described_class.new(record) }

  before do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(platform)
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:service_user).and_return(user)
    allow(Gitlab::Auth::CurrentUserMode).to receive(:bypass_session!).and_yield
  end

  it 'fails when there is no platform project' do
    allow(Gitlab::EnvironmentAgent::Cluster).to receive(:platform_project).and_return(nil)

    expect { service.execute }.to raise_error(described_class::Error, /platform project/)
  end

  it 'makes the runner of the group and asks the platform pipeline for its manager' do
    expect(service.execute.state).to eq(:waiting)

    runner = record.reload.runner
    expect(record).to be_status_provisioning
    expect(runner).to be_group_type
    expect(runner.groups).to eq([group])
    expect(runner.tag_list).to eq(['container'])
    expect(runner.run_untagged).to be(true)
    expect(platform.ci_pipelines.last.variables.map(&:key))
      .to include('GROUP_RUNNER_ACTION', 'GROUP_RUNNER_GROUP', 'GROUP_RUNNER_TOKEN', 'GROUP_RUNNER_CONCURRENCY')
  end

  it 'keeps the same runner when it runs again' do
    service.execute
    record.update!(status: :pending)

    expect { described_class.new(record.reload).execute }.not_to change { Ci::Runner.count }
  end

  it 'is ready once the manager has called GitLab after the pipeline' do
    service.execute
    record.reload.runner.update!(contacted_at: 1.minute.from_now)

    expect(described_class.new(record).execute.state).to eq(:ready)
    expect(record.reload).to be_status_ready
  end

  it 'goes back to pending when the manager never came' do
    service.execute
    record.update_columns(updated_at: 1.hour.ago)

    expect(described_class.new(record).execute.state).to eq(:waiting)
    expect(record.reload).to be_status_pending
    expect(record.last_error).to be_present
  end
end
