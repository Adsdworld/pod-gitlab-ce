# frozen_string_literal: true

module Gitlab
  module Database
    module Partitioning
      class PartitionManager
        # Shared state of the steps a PartitionManager runs. Steps log through the manager's
        # payload, so their entries keep the PartitionManager class_name.
        class Context
          attr_reader :model, :connection

          def initialize(model, connection:, log_payload:)
            @model = model
            @connection = connection
            @log_payload = log_payload
          end

          def log_payload(**params)
            @log_payload.call(**params)
          end

          def with_lock_retries(&block)
            Gitlab::Database::Partitioning::WithPartitioningLockRetries.new(
              klass: PartitionManager,
              logger: Gitlab::AppLogger,
              connection: connection,
              extra_log_params: { table_name: model.table_name }
            ).run(raise_on_exhaustion: true, &block)
          end

          def identifier(partition)
            "#{Gitlab::Database::DYNAMIC_PARTITIONS_SCHEMA}.#{partition.partition_name}"
          end
        end
      end
    end
  end
end
