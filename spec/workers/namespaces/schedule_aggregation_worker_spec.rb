# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Namespaces::ScheduleAggregationWorker, :clean_gitlab_redis_shared_state, feature_category: :source_code_management do
  let_it_be(:group) { create(:group) }

  subject(:worker) { described_class.new }

  describe '.schedule_for', :clean_gitlab_redis_queues_metadata do
    let_it_be(:subgroup) { create(:group, parent: group) }
    let_it_be(:project) { create(:project, group: group) }
    let_it_be(:subgroup_project) { create(:project, group: subgroup) }

    subject(:schedule) do
      described_class.schedule_for(project.namespace)
      described_class.schedule_for(subgroup_project.namespace)
    end

    it 'schedules one delayed job for the root namespace' do
      stub_feature_flags(schedule_namespace_aggregation_by_root: group)

      freeze_time do
        schedule

        expect(described_class.jobs).to contain_exactly(
          a_hash_including('args' => [group.id], 'at' => described_class::ROOT_DELAY.from_now.to_f)
        )
      end
    end

    it 'schedules a follow-up job for an update that arrives while a job runs' do
      stub_feature_flags(schedule_namespace_aggregation_by_root: group)

      described_class.schedule_for(group)
      job = described_class.jobs.sole
      described_class.clear

      Gitlab::SidekiqMiddleware::DuplicateJobs::Server.new.call(described_class.new, job, job['queue']) do
        described_class.schedule_for(group)
      end

      expect(described_class.jobs).to contain_exactly(a_hash_including('args' => [group.id], 'at' => be_present))
    end

    it 'checks the flag against a personal root namespace' do
      personal_namespace = create(:namespace)
      stub_feature_flags(schedule_namespace_aggregation_by_root: personal_namespace)

      described_class.schedule_for(personal_namespace)

      expect(described_class.jobs).to contain_exactly(
        a_hash_including('args' => [personal_namespace.id], 'at' => be_present)
      )
    end

    it 'enqueues nothing without a namespace' do
      described_class.schedule_for(nil)

      expect(described_class.jobs).to be_empty
    end

    context 'when schedule_namespace_aggregation_by_root is disabled' do
      before do
        stub_feature_flags(schedule_namespace_aggregation_by_root: false)
      end

      it 'enqueues one job for each namespace' do
        schedule

        expect(described_class.jobs.pluck('args')).to contain_exactly([group.id], [subgroup.id])
        expect(described_class.jobs).to all(exclude('at'))
      end
    end
  end

  context 'when group is the root ancestor' do
    context 'when aggregation schedule exists' do
      it 'does not create a new one' do
        stub_aggregation_schedule_statistics

        Namespace::AggregationSchedule.safe_find_or_create_by!(namespace_id: group.id)

        expect do
          worker.perform(group.id)
        end.not_to change { Namespace::AggregationSchedule.count }
      end
    end

    context 'when aggregation schedule does not exist' do
      it 'creates one' do
        stub_aggregation_schedule_statistics

        expect do
          worker.perform(group.id)
        end.to change { Namespace::AggregationSchedule.count }.by(1)

        expect(group.aggregation_schedule).to be_present
      end
    end
  end

  context 'when group is not the root ancestor' do
    let(:parent_group) { create(:group) }
    let(:group) { create(:group, parent: parent_group) }

    it 'creates an aggregation schedule for the root' do
      stub_aggregation_schedule_statistics

      worker.perform(group.id)

      expect(parent_group.aggregation_schedule).to be_present
    end
  end

  context 'when another job creates the schedule and a refresh removes it before the lookup' do
    it 'tracks the conflict instead of failing' do
      Namespace::AggregationSchedule.insert({ namespace_id: group.id })
      allow_next_found_instance_of(Group) do |namespace|
        allow(namespace).to receive(:aggregation_scheduled?).and_return(false)
      end
      allow(Namespace::AggregationSchedule).to receive(:find_by).with({ namespace_id: group.id }).and_return(nil)

      expect(Gitlab::ErrorTracking).to receive(:track_exception).with(ActiveRecord::RecordNotUnique, anything)

      worker.perform(group.id)
    end
  end

  context 'when namespace does not exist' do
    it 'returns early' do
      expect { worker.perform(non_existing_record_id) }
        .not_to change { Namespace::AggregationSchedule.count }
    end
  end

  it_behaves_like 'an idempotent worker' do
    let(:job_args) { [group.id] }

    it 'creates a single aggregation schedule' do
      expect { worker.perform(*job_args) }
        .to change { Namespace::AggregationSchedule.count }.by(1)
      expect { worker.perform(*job_args) }
        .not_to change { Namespace::AggregationSchedule.count }
    end
  end

  def stub_aggregation_schedule_statistics
    # Namespace::Aggregations are deleted by
    # Namespace::AggregationSchedule::schedule_root_storage_statistics,
    # which is executed async. Stubing the service so instances are not deleted
    # while still running the specs.
    expect_next_instance_of(Namespace::AggregationSchedule) do |aggregation_schedule|
      expect(aggregation_schedule)
        .to receive(:schedule_root_storage_statistics)
    end
  end
end
