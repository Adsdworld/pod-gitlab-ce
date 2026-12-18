# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::Database::Partitioning::PartitionManager::Context, feature_category: :database do
  let(:log_payload) { ->(**params) { params.merge(class_name: 'PartitionManager') } }
  let(:context) { described_class.new(Issue, connection: ApplicationRecord.connection, log_payload: log_payload) }

  describe '#log_payload' do
    it 'delegates to the given payload builder' do
      expect(context.log_payload(message: 'hi')).to eq(message: 'hi', class_name: 'PartitionManager')
    end
  end

  describe '#identifier' do
    it 'qualifies the partition name with the dynamic partitions schema' do
      partition = instance_double(Gitlab::Database::Partitioning::TimePartition, partition_name: 'p_1')

      expect(context.identifier(partition)).to eq("#{Gitlab::Database::DYNAMIC_PARTITIONS_SCHEMA}.p_1")
    end
  end
end
