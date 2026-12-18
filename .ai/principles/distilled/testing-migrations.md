---
source_checksum: 019dc277c8dae2db
distilled_at_sha: afe7e52b56c35810bcdf48113e8db76b04c90341
---
<!-- Auto-generated from docs.gitlab.com by gitlab-ai-principles-distiller — do not edit manually -->

# Testing Migrations Principles

## Checklist

### When to Write a Migration Test

- Write a migration test only when it can catch a bug that no other test catches — migration tests are slow and add time to every pipeline that runs them.
- Write migration tests for background migrations (`lib/gitlab/background_migration`).
- Write migration tests for data migrations that have their own SQL or that read data to decide what to write.
- Write a test for each branch of a migration with a condition, such as `Gitlab.com_except_jh?`.
- Write migration tests for post-deployment migrations (`db/post_migrate`) that queue a batched background migration.
- DO NOT write a test for a migration that only calls existing helpers with values fixed in the source (for example, `create_or_update_plan_limit` for a list of plans) — such a test only repeats the migration.

### File Placement and Tagging

- Place migration specs in `(ee/)spec/migrations/` or `spec/lib/(ee/)background_migrations/` — the `:migration` RSpec tag is applied automatically.
- When testing a migration against a database schema other than `:gitlab_main` (for example `:gitlab_ci`), explicitly specify it with an RSpec tag like `migration: :gitlab_ci`.

### Loading Migration Files

- Use `require_migration!` at the top of every migration spec to load the migration file (migration files are not autoloaded by Rails).
- When a spec requires multiple migration files, pass the filename explicitly to additional calls: `require_migration!('populate_bar_column')`.

### Test Data

- Use the `table` helper to create test data in migration specs (e.g., `table(:projects).create!(...)`); DO NOT use FactoryBot in migration specs, as it relies on application code that may change after the migration runs.

### Running the Migration Under Test

- Use the `migrate!` helper to run the migration under test; DO NOT call the migration's `up` method directly, as `migrate!` also bumps the schema version in `schema_migrations` (required for the `after` hook to work correctly).
- Use the `reversible_migration` helper to test migrations that implement `change` or both `up` and `down` hooks; it verifies that state after reversal matches state before the migration ran.

### Custom Matchers for Background Migrations

- Use the `have_scheduled_batched_migration` matcher to verify that a `BatchedMigration` record was created with the expected class, table, column, job arguments, and attributes (e.g., `interval`).
- Use the `be_finalize_background_migration_of` matcher to verify that a migration calls `finalize_background_migration` with the expected background migration class.

### Transaction Behavior

- DO NOT depend on a database transaction being present in migration specs — these tests use a deletion cleanup strategy and do not run within a transaction.
- Add `:migration_with_transaction` metadata only when testing migrations that alter seeded data in `deletion_except_tables`, so the test runs within a transaction and data is rolled back to original values.

## Authoritative sources

For the full picture, see:

- doc/development/testing_guide/testing_migrations_guide.md

