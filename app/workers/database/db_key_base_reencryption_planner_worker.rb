# frozen_string_literal: true

module Database # rubocop:disable Gitlab/BoundedContexts -- home of the other database maintenance workers
  # Enqueues one {Gitlab::BackgroundOperation::ReencryptEncryptedColumns} operation per table with columns
  # encrypted with `db_key_base`, except {SKIPPED_TABLES}, and one
  # {Gitlab::BackgroundOperation::ReencryptEncryptedFiles} operation per table with files encrypted with it:
  # sensitive tables first, then tables with encrypted tokens, the others, the files, and {LAST_TABLES}.
  #
  # The first pass has `[key_family, rotation_id]` as job arguments. Once every table's first pass is finished,
  # each table gets verification passes from its beginning, with `[key_family, rotation_id, 'verify', number]`
  # as job arguments. A table is done when a pass re-encrypts no rows and has no conflict, and the rotation is
  # complete when every table is done. Rows that no key decrypts don't keep a table going: they fail the same way
  # on every pass, and there's nothing to rotate. Rows whose re-encrypted values the database rejected are still
  # on the old key, so a pass that leaves only those makes the table exhausted, without more passes that would be
  # rejected again. The progress is kept in
  # {Gitlab::Encryption::DbKeyBaseRotation::RotationState}, since finished operations are detached.
  class DbKeyBaseReencryptionPlannerWorker # rubocop:disable Sidekiq/EnforceDatabaseHealthSignalDeferral -- the operations it enqueues pause on database health signals
    include ApplicationWorker
    include ExclusiveLeaseGuard

    data_consistency :sticky
    feature_category :cell
    urgency :low
    # Not `until_executed`: it holds the lock while `perform` runs, which would drop the planner's own reschedule.
    # The lease keeps runs from overlapping.
    deduplicate :until_executing, including_scheduled: true
    idempotent!

    # The scheduler runs up to `background_operations_max_jobs` (10 by default) per database
    MAX_UNFINISHED_OPERATIONS = 5
    RESCHEDULE_DELAY = 15.minutes
    LEASE_TIMEOUT = 10.minutes

    # A pass starts each table over, so a row that keeps failing doesn't make it run forever
    MAX_VERIFICATION_PASSES = 3
    VERIFICATION = 'verify'
    # The key family of the operations' first job argument. See
    # {Gitlab::BackgroundOperation::ReencryptEncryptedColumns::KEY_FAMILIES}.
    KEY_FAMILY = 'db_key_base'

    # Pass 0 is the first pass, and the others verify it. `operations` are the pass's operations so far.
    Pass = Struct.new(:number, :operations)

    # Most sensitive first, so that a partial run covers them.
    FIRST_TABLES = %w[
      application_settings
      ci_variables
      ci_group_variables
      ci_instance_variables
      ci_pipeline_schedule_variables
      integrations
      issue_tracker_data
      jira_tracker_data
      zentao_tracker_data
      slack_integrations
      web_hooks
    ].freeze

    # Huge and low value, so they come last.
    LAST_TABLES = %w[ci_job_variables p_ci_pipeline_variables].freeze

    # A job token is only accepted while its build runs, and new builds get the current key, so old
    # tokens age out. Walking billions of builds to find the few that hold one costs far too much.
    SKIPPED_TABLES = %w[p_ci_builds].freeze

    # The groups of tables, in the order they're enqueued. Tokens are credentials, and files are slow.
    GROUP_ORDER = %i[first tokens other_rows files last].freeze

    # @param table_names [Array<String>, nil] the tables to re-encrypt, or nil for every table
    # @return [Array<Gitlab::Encryption::DbKeyBaseRotation::Table, Gitlab::Encryption::DbKeyBaseRotation::FileTable>]
    #   the tables, in the order to enqueue them
    # @raise [ArgumentError] when a table has no column or file encrypted with `db_key_base`, or is skipped
    def self.tables(table_names = nil)
      row_tables = Gitlab::Encryption::DbKeyBaseRotation::Registry.tables
        .reject { |table| SKIPPED_TABLES.include?(table.name) }
      tables = (row_tables + Gitlab::Encryption::DbKeyBaseRotation::FileTable.tables).sort_by { |table| sort_key(table) }
      return tables if table_names.nil?

      skipped_names = table_names & SKIPPED_TABLES
      raise ArgumentError, "#{skipped_names.join(', ')} is not re-encrypted: its tokens age out" if skipped_names.any?

      unknown_names = table_names - tables.map(&:name)
      if unknown_names.any?
        raise ArgumentError, "No column or file encrypted with db_key_base in #{unknown_names.join(', ')}"
      end

      tables.select { |table| table_names.include?(table.name) }
    end

    # @param table_names [Array<String>, nil] the tables to re-encrypt, or nil for every table
    def perform(table_names = nil)
      return if Gitlab::Database.read_only?
      return if Gitlab::Encryption::KeyProvider[:db_key_base].decryption_keys.one?

      # Runs with other tables aren't deduplicated, and would each count the operations before enqueuing
      obtained = false
      try_obtain_lease do
        obtained = true
        plan(table_names)
      end

      self.class.perform_in(RESCHEDULE_DELAY, table_names) unless obtained
    end

    # @return [Array] the table's group, then its place in that group's list, then its name
    def self.sort_key(table)
      table_group = group(table)
      listed = { first: FIRST_TABLES, files: Gitlab::Encryption::DbKeyBaseRotation::FileTable::DEFINITIONS.keys,
                 last: LAST_TABLES }.fetch(table_group, [])

      [GROUP_ORDER.index(table_group), listed.index(table.name) || 0, table.name]
    end
    private_class_method :sort_key

    # @return [Symbol] one of {GROUP_ORDER}
    def self.group(table)
      return :files if table.is_a?(Gitlab::Encryption::DbKeyBaseRotation::FileTable)
      return :first if FIRST_TABLES.include?(table.name)
      return :last if LAST_TABLES.include?(table.name)
      return :tokens if table.encrypted_columns.any?(Gitlab::Encryption::DbKeyBaseRotation::TokenColumn)

      :other_rows
    end
    private_class_method :group

    private

    def plan(table_names)
      rotation_id = Gitlab::BackgroundOperation::ReencryptEncryptedColumns.current_rotation_id
      state = Gitlab::Encryption::DbKeyBaseRotation::RotationState.new(rotation_id, key_family: KEY_FAMILY)
      passes = self.class.tables(table_names).index_with { |table| next_pass(table, state) }
      complete_rotation(state) if table_names.nil? && passes.each_value.all?(:done)

      # Verification passes catch the rows that nodes still on the old config updated below the cursor
      first_passes_done = passes.each_value.none? { |pass| pass.is_a?(Pass) && pass.number == 0 }
      passes.select! { |_table, pass| pass.is_a?(Pass) && (pass.number == 0 || first_passes_done) }

      self.class.perform_in(RESCHEDULE_DELAY, table_names) if enqueue_passes(rotation_id, passes)
    end

    # @note Returns whether a table waits for a free slot
    def enqueue_passes(rotation_id, passes)
      unfinished_counts = {}
      waiting = false

      passes.each do |table, pass|
        next unless pass.operations.all?(&:failed?)

        connection = connection_for(table)
        database = Gitlab::Database.db_config_name(connection)
        unfinished_counts[database] ||= unfinished_count(connection, rotation_id)

        if unfinished_counts[database] >= MAX_UNFINISHED_OPERATIONS
          waiting = true
          next
        end

        enqueue(table, job_arguments(rotation_id, pass.number))
        unfinished_counts[database] += 1
      end

      waiting
    end

    def lease_timeout
      LEASE_TIMEOUT
    end

    def lease_taken_log_level
      :info
    end

    # @note Returns the pass to run or that's running, or `:done` when a verification pass re-encrypted no rows
    #   and had no conflict, `:stopped` when an operation stopped, and `:exhausted` after
    #   {MAX_VERIFICATION_PASSES}, or after a verification pass whose only finds were rows the database rejected
    def next_pass(table, state)
      status = state.table_status(table.name)
      return status if status.is_a?(Symbol)

      ((status ? status + 1 : 0)..MAX_VERIFICATION_PASSES).each do |number|
        operations = operations_for(table, job_arguments(state.rotation_id, number))
        return :stopped if operations.any?(&:stopped?)

        # A failed operation of the pass left its range behind
        state.found_rows!(table.name, number) if number > 0 && operations.any?(&:failed?)
        return Pass.new(number, operations) if operations.none?(&:finished?)

        status = finish_pass(table, state, number)
        return status if status.is_a?(Symbol)
      end

      exhaust(table, state, exhausted_by: :max_verification_passes)
    end

    def finish_pass(table, state, number)
      return record_table_status(state, table, number) if number == 0 || state.found_rows?(table.name, number)
      # Only rows the database rejects again on every pass are left
      return exhaust(table, state, exhausted_by: :rejected_rows) if state.rejected_rows?(table.name, number)

      record_table_status(state, table, :done)
    end

    def exhaust(table, state, exhausted_by:)
      log_exhausted(table, state.rotation_id, exhausted_by)
      record_table_status(state, table, :exhausted)
    end

    def record_table_status(state, table, status)
      if status.is_a?(Symbol)
        state.finish_table!(table.name, status)
      else
        state.record_finished_pass!(table.name, status)
      end

      status
    end

    def job_arguments(rotation_id, pass_number)
      pass_number == 0 ? [KEY_FAMILY, rotation_id] : [KEY_FAMILY, rotation_id, VERIFICATION, pass_number]
    end

    def enqueue(table, arguments)
      worker_class.enqueue(
        job_class_name(table),
        table.name,
        table.key_columns.first,
        job_arguments: arguments,
        enqueued_by: self.class.name
      )
    end

    def complete_rotation(state)
      return unless state.complete!

      Gitlab::AppLogger.info(
        Labkit::Fields::CLASS_NAME => self.class.name,
        Labkit::Fields::LOG_MESSAGE => 'db_key_base_reencryption_completed',
        key_family: KEY_FAMILY,
        rotation_id: state.rotation_id
      )
    end

    def log_exhausted(table, rotation_id, exhausted_by)
      Gitlab::AppLogger.warn(
        Labkit::Fields::CLASS_NAME => self.class.name,
        Labkit::Fields::LOG_MESSAGE => 'db_key_base_reencryption_verification_exhausted',
        table_name: table.name,
        key_family: KEY_FAMILY,
        rotation_id: rotation_id,
        exhausted_by: exhausted_by
      )
    end

    # @note Operations are stored in the database of their table. There are few per rotation, one per
    #   failed run.
    def operations_for(table, arguments)
      Gitlab::Database::SharedModel.using_connection(connection_for(table)) do
        worker_class.with_config(job_class_name(table), table.name, table.key_columns.first, arguments).to_a
      end
    end

    # @note Counts the rotation's operations of every table and pass, not only the given ones, so that runs
    #   for other tables share the cap.
    def unfinished_count(connection, rotation_id)
      Gitlab::Database::SharedModel.using_connection(connection) do
        scope = worker_class.with_statuses(:queued, :active, :paused)
          .for_job_class(Gitlab::BackgroundOperation::ReencryptEncryptedColumns::ALL_JOB_CLASS_NAMES)

        (0..MAX_VERIFICATION_PASSES).map { |number| scope.with_job_arguments(job_arguments(rotation_id, number)) }
          .reduce(:or)
          .count
      end
    end

    def connection_for(table)
      worker_class.table_connection_info(table.name).last
    end

    def job_class_name(table)
      Gitlab::BackgroundOperation::ReencryptEncryptedColumns.job_class_name(table)
    end

    def worker_class
      Gitlab::Database::BackgroundOperation::WorkerCellLocal
    end
  end
end
