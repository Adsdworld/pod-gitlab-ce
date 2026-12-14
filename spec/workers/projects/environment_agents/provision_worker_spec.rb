# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Projects::EnvironmentAgents::ProvisionWorker, feature_category: :groups_and_projects do
  let_it_be(:record) { create(:project_environment_agent) }

  it_behaves_like 'an idempotent worker' do
    let(:job_args) { [record.id] }

    before do
      allow_next_instance_of(Projects::EnvironmentAgents::ProvisionService) do |service|
        allow(service).to receive(:execute).and_return(
          Projects::EnvironmentAgents::ProvisionService::Result.new(state: :ready))
      end
    end
  end

  describe '#perform' do
    let(:service) { instance_double(Projects::EnvironmentAgents::ProvisionService) }

    before do
      allow(Projects::EnvironmentAgents::ProvisionService).to receive(:new).with(record).and_return(service)
    end

    it 'polls again while the agent is not connected' do
      allow(service).to receive(:execute).and_return(
        Projects::EnvironmentAgents::ProvisionService::Result.new(state: :waiting))

      expect(described_class).to receive(:perform_in).with(15.seconds, record.id)

      described_class.new.perform(record.id)
    end

    it 'does nothing for a ready record' do
      record.update!(status: :ready)

      expect(service).not_to receive(:execute)

      described_class.new.perform(record.id)
    end

    it 'does nothing for a missing record' do
      expect { described_class.new.perform(non_existing_record_id) }.not_to raise_error
    end

    it 'keeps the error and raises so that Sidekiq retries' do
      allow(service).to receive(:execute).and_raise(StandardError, 'boom')

      expect { described_class.new.perform(record.id) }.to raise_error(StandardError, 'boom')
      expect(record.reload.last_error).to eq('boom')
    end
  end
end
