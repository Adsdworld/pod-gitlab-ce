---
source_checksum: ea49969d3881342e
distilled_at_sha: aaf3967a4fe590e54615cf25852b208757c3a290
---
<!-- Auto-generated from docs.gitlab.com by gitlab-ai-principles-distiller — do not edit manually -->

# RSpec (Backend Testing) Principles

## Checklist

### Test Levels and Placement

- Place unit tests in the corresponding `spec/` subdirectory matching the source path (for example, `app/models/` → `spec/models/`, `app/services/` → `spec/services/`, `lib/` → `spec/lib/`).
- Place feature (system) specs in `spec/features/`; name files `ROLE_ACTION_spec.rb` (for example, `user_changes_password_spec.rb`).
- Place EE-specific specs under `ee/spec/` following the same structure.
- Prefer request specs over controller specs; use request specs for API endpoints (GitLab is transitioning away from controller specs).
- DO NOT write a system/feature test when the behavior can be fully covered by unit or integration tests; use the lowest effective test level.
- Use system tests only when: the component is small, internal object/database state must be verified, and it cannot be tested at a lower level.
- DO NOT add `:js` to a feature spec unless the test genuinely requires JavaScript reactivity in the browser (headless browser is significantly slower).

### General RSpec Guidelines

- Use a single, top-level `RSpec.describe ClassName` block.
- Use `.method` to describe class methods and `#method` to describe instance methods.
- Use `context` to test branching logic (enforced by the `RSpec/AvoidConditionalStatements` RuboCop cop).
- Match the ordering of tests to the ordering in the class.
- Prefer table-based tests over multiple `context` blocks that differ only in their `let` values.
- Follow the Four-Phase Test pattern, using newlines to separate phases.
- Use `Gitlab.config.gitlab.host` rather than hard-coding `'localhost'`; use `example.com` / `gitlab.example.com` for literal URLs in tests.
- DO NOT assert against the absolute value of a sequence-generated attribute.
- Use `non_existing_record_id`, `non_existing_record_iid`, or `non_existing_record_access_level` when a value must not exist, and use `non_existing_project_hashed_path` for an unused valid hashed storage path; DO NOT use arbitrary values such as `123`, `1234`, or `999`, which can exist in CI.
- DO NOT query `Model.maximum(:id) + 1` or `Model.last.id + 1` to calculate an unused ID; these queries can race with concurrent writes and add an unnecessary query. Use a non-existing record helper instead.
- DO NOT use `expect_any_instance_of` or `allow_any_instance_of` in RSpec.
- DO NOT supply the `:each` argument to hooks — it's the default.
- Prefer `before`/`after` hooks scoped to `:context` over `:all`.
- Use a Capybara matcher such as `find('.js-foo')` before calling `evaluate_script` or `execute_script` on an element, to ensure the element exists.
- Treat `evaluate_script` and `execute_script` as point-in-time reads that do not wait: assert a visible outcome or use `wait_for` before reading state with a script, and retrieve related values in a single `evaluate_script` call so they describe the same browser state.
- Use `focus: true` to isolate parts of the specs you want to run.
- Use `:aggregate_failures` when there is more than one expectation in a test.
- Use `specify` rather than `it do` for empty test description blocks that are self-explanatory.
- Set feature category metadata on every RSpec example (see the feature categorization guide).
- Verify a new test fails in the expected way before asserting it passes — invert the condition or remove the behavior under test to confirm the failure message is meaningful.
- Add the `:eager_load` tag when a test depends on all application code being loaded.
- Before running mailer specs, build the email CSS once with `yarn build:css`. Mailer specs use the asset pipeline to inline email styles.
- Use `if: Gitlab.ee?` or `unless: Gitlab.ee?` on context/spec blocks to run tests depending on whether `FOSS_ONLY=1` is set.

### Matching Examples to Scenarios

- Ensure each example's setup, including inherited hooks and `let` values, matches its description; override the relevant role, trait, visibility, feature flag, or configuration value explicitly when the parent group sets up a different scenario (for example, a `context 'for a private project'` must use a private project).
- Ensure the subject or action in a `describe '#method'` / `describe '.method'` group calls the named method — a copied assertion can leave a call to the wrong method that still passes.
- Choose assertions that distinguish the intended behavior from a neighboring case; when both cases return the same result, verify the distinguishing setup or side effect.
- DO NOT delete an example group solely because of an `RSpec/RepeatedExampleGroupBody` offense; first check coverage. If the groups intend different scenarios, add the missing setup or action; if both exercise the same scenario, keep one group with an accurate description.
- Verify that fixture data provides more than one possible result when testing randomized selection; assert the bounds passed to the random generator or use controlled results rather than relying on repeated random draws.

### `subject` and `let` Variables

- Prefer `let_it_be` over `let` or `let!` for database-persisted objects that do not change between examples.
- Use `let_it_be_with_reload` when the test modifies the object and needs the database state rolled back between examples; use `let_it_be_with_refind` only when `reload` is insufficient.
- Use `let` to reduce duplication across an entire spec file; use local variables inside `it` blocks for variables used by only one test.
- Prefer local variables over `let`, `let` over `let!`, and `let!` over instance variables.
- DO NOT define a `let` variable inside the top-level `describe` block that is only used in a nested `context` — keep the definition as close as possible to where it is used.
- DO NOT define a `let` variable that's only used by the definition of another — use a helper method instead.
- DO NOT override the definition of one `let` variable with another where it can be avoided.
- Use `let!` only when strict evaluation with defined order is required.
- DO NOT reference `subject` directly in examples — use a named subject `subject(:name)` or a `let` variable instead.
- Treat objects inside `let_it_be` as immutable; `freeze: true` is the project default. When an example must modify one, use `let_it_be_with_reload` or `let_it_be_with_refind` so it is restored between examples.
- DO NOT use `freeze: false` alone to fix a mutation of a shared record — it does not restore the object between examples. Exception: use it when changes cannot leak into later examples, such as setup performed once in `before_all`.
- Prefer `let` for inexpensive in-memory objects (`build_stubbed` objects, presenters, pagination objects), especially when examples modify them — reload restores persisted state, not unsaved attributes or children.
- Reuse an existing outer `let_it_be` when nested groups need the same record; share setup at the narrowest common scope, remove unused (eager) `let_it_be` definitions, and DO NOT define the same memoized helper name twice in one group (`RSpec/OverwritingSetup`).
- DO NOT use `let_it_be` when the factory uses stubs (`allow`); use `let` instead, or change the factory to avoid stubs.
- Ensure `let_it_be` blocks do not depend on a `before` block — `let_it_be` executes in `before(:all)` before per-example `before` hooks run.
- Decline Danger's `let` → `let_it_be` suggestion only when examples modify the object (use `let_it_be_with_reload`, or keep `let` for few examples), the factory stubs methods with `allow`, or the spec is a migration spec, Rake task spec, or tagged `:delete`; state which reason applies.

### Common Test Setup

- Use `let_it_be` and `before_all` (from `test-prof`) instead of `before(:all)` / `before(:context)` to share objects across examples without manual cleanup.
- DO NOT use `let_it_be` or `before_all` in migration specs, Rake task specs, or specs tagged `:delete` — they do not work with DatabaseCleaner's deletion strategy; use `let` / `let!` and `before` instead.
- Use `before_all` (not `before`) to assign roles to `let_it_be` objects shared across examples in a context (enforced by the `RSpec/BeforeAllRoleAssignment` RuboCop rule); alternatively, pass membership directly to the factory via transient attributes such as `developers:`, `maintainers:`, or `owner_of:`.

### Table-Based / Parameterized Tests

- Include `using RSpec::Parameterized::TableSyntax` when using table syntax
- DO NOT use procs, stateful objects, or FactoryBot-created objects directly in `where` blocks — use `ref(:symbol)` instead

### Factories

- Place factory definitions in `spec/factories/`, named using the pluralization of their corresponding model
- Define only one top-level factory per file
- DO NOT define attributes in a factory that are not required for the record to pass validation
- DO NOT supply attributes to a factory call that the test does not require.
- Call `create(...)` / `build(...)` directly instead of `FactoryBot.create(...)`.
- Use traits to clean up factory definitions and usages
- Use implicit, explicit, or inline associations instead of `create`/`build` in callbacks for association setup. Exception: when an association must be assigned in a callback, use `evaluator.association(...)` instead of hard-coding `create` / `create_list` (enforced by `RSpec/FactoryBot/StrategyInCallback`).
- When creating factories with `has_many` and `belongs_to` associations, use the `instance` method to refer to the object being built (prevents unnecessary record creation via interconnected associations).
- Use `association(:child, strategy: :build, parent: instance)` for a `has_many` / `has_one` child that references an unsaved parent; keep `after(:create)` (with a comment explaining why) only for association setup that requires a saved parent.
- Define association defaults as factory attributes so caller-supplied values (existing record, `[]`, `nil`) replace them; DO NOT append to, replace, or modify associations supplied by the caller. Convert a raw foreign key attribute to an association only when the model declares that association.
- Read the alternate name from `@overrides` in the default (for example `group { @overrides[:namespace] || association(:group) }`) when a model exposes one relation under two names.
- Pass the existing parent to default factory associations, including defaults defined in traits, so they do not create an unrelated parent.
- Verify each supported build strategy (`build`, `build_stubbed`, `create`), caller overrides, and persisted relationships after `reload` when changing how a factory sets up associations.
- Pass `project:` or `group:` when building membership records with `build_stubbed` (for example `build_stubbed(:project_member, project: project, user: user)`) so no additional project or group is built.
- DO NOT use `skip_callback` in factories
- DO NOT use `allow(object).to receive(:method)` in factories (incompatible with `let_it_be`); use `stub_method` instead, and restore with `restore_original_method` / `restore_original_methods` in `after(:create)`.
- Use `stub_member_access_level` to stub member access levels for `build_stubbed` factory stubs; DO NOT use it when the test relies on persisted `project_authorizations` or `Member` records.
- Consider writing specs for factories that contain custom logic (for example, `after(:build)` hooks); place factory specs in `spec/factories_specs/`.

### Fixtures and Repositories

- Place all fixtures under `spec/fixtures/`.
- Pick the repository trait that matches what the test actually needs: omit any repository trait when the test does not touch Git; use `:small_repo` when the test only needs a non-empty repository (one commit, valid default branch); use `:custom_repo` when the test needs specific file paths or contents; use `:repository` only when the test depends on the full `gitlab-test` history (branches, tags, merge conflicts); use `:empty_repo` only when the test must distinguish a repository that exists but has no commits.

### Test Performance

- Prefer `build_stubbed` > `build` > `create`; DO NOT `create` an object when `build`, `build_stubbed`, `attributes_for`, `spy`, or `instance_double` suffices — database persistence is slow.
- Use `instance_double` and `spy` instead of `FactoryBot.build(...)` when no real object behavior is needed.
- Prefer `build_stubbed` unless the code under test persists the object or relies on real association records; DO NOT assume `build` avoids database writes (`create` in attribute blocks and `after(:build)` callbacks, such as user state traits `:blocked` / `:banned`, can write) — use `build_stubbed(:user, state: 'blocked')` when a test only reads the resulting state.
- Set attributes and associations in the factory call instead of saving the record again in a hook, and build the object the code receives directly instead of creating a parent only to retrieve a child (suppress unneeded default children, such as `package_files: []`). Exception: keep persisted setup when the test exercises a query, callback, or state transition.
- Remove unused setup before optimizing it, but check the behavior under test first — a record can be relevant without an explicit reference (for example, when a query must exclude it).
- Keep every assertion when speeding up a spec: DO NOT weaken a matcher (for example, `eq(expected_list)` to `be_present`), and DO NOT `skip`, `xit`, comment out, or delete examples to save time. Exception: remove an example only when another spec makes the same assertions.
- DO NOT invent RSpec metadata tags to mark examples — only keys in `spec/support/known_rspec_metadata_keys.yml` are allowed and an unknown tag fails the spec; use a `let` (for example, `let(:isolated_repository) { true }`) to mark contexts inside one file.
- Run a spec that shares setup (such as `let_it_be`) a few times with `RSPEC_ORDER=random bin/rspec <spec>` before pushing, since files listed in `rspec_order_todo.yml` otherwise run in a fixed order.
- Pass only the factory traits the test actually exercises (a trait such as `:repository` is an expensive capability).
- Scope capabilities such as `:sidekiq_inline` to the examples that need them instead of applying them to an entire group.
- Pass an existing parent explicitly when several factory calls should share the same record (for example `create(:wiki_page, project: project)`), using `let_it_be_with_reload` if the shared record is modified (default `let_it_be` freezes it); keep distinct parents when their differences are part of the scenario.
- Use `FactoryDefault` (`create_default`) with `factory_default: :keep` to reuse a single object for all calls to a named factory in implicit parent associations across a suite.
- Run `FDOC=1 bin/rspec` (Factory Doctor) to find unnecessary database persistence; run `FPROF=1 bin/rspec` (Factory Profiler) to identify repetitive factory creation and cascades.
- Use `bin/rspec-stackprof --speedscope=true <spec>` to generate a flamegraph and identify where a slow test spends its time.
- Combine multiple assertions on an expensive action into a single example rather than repeating the action; use `:aggregate_failures` when combining.
- Mock expensive external operations (shell-outs, Git commands, network calls, binary compilation) in feature and integration specs using `allow` / `expect(...).to receive(...)` stubs or RSpec doubles; if a unit test already verifies the output, stub it in higher-level specs.
- Profile slow specs with `bundle exec rspec --profile -- path/to/spec.rb` to identify the most expensive examples.
- DO NOT request capabilities you don't need (`:js`, `:clean_gitlab_redis_cache`, `:request_store`, etc.) — each adds setup overhead.
- Use `fast_spec_helper` instead of `spec_helper` for classes well-isolated from Rails (skips gem loading, Rails boot, Gitaly/Shell setup); use `rubocop_spec_helper` for RuboCop-related specs.
- For specs using `fast_spec_helper`, load dependencies outside `lib/` with `require` in the library file that needs them, or in the spec if necessary. DO NOT use `require_dependency`.
- Profile and optimize a slow shared example as a local spec before extracting it into a shared context; prefer `build_stubbed` or `build` over `create` in shared examples.
- Split a spec file that still takes more than five minutes after optimization to improve CI job balance. Use one MR per original file, group examples by topic, keep their class and metadata, and verify the example count with `rspec --dry-run`. Update references to the original path and check `[RSpecRunTime]` in CI to aim for files under five minutes.

### Minimal Test Data

- Use the smallest dataset that exercises the behavior (for example, two records to show a result has more than one item; `limit` and `limit + 1` records for a limit test) — `FactoryBot/ExcessiveCreateList` flags large lists, but smaller lists can still contain unnecessary records.
- Stub configurable pagination limits, validation limits, and batch sizes to a small value (two or three) via `stub_const` or the configuration reader when the production value is not under test; derive record counts and expected results from the stubbed limit and describe the behavior (such as 'returns at most the limit') rather than the production number.
- Choose a small `per_page:`, `first:`, or `limit:` value and create enough records to cover the required page boundaries; include a partial final batch in batch-loop tests when it needs coverage.
- Start N+1 tests with two or three additional records, verify the test fails when the query optimization is removed, create distinct associated records so a shared association does not hide repeated queries, and use warm-up requests rather than a larger dataset to deal with caches.
- Explain why a limit cannot be reduced when the test needs that many records, and preserve the scenario (later pages, multiple batches) when reducing counts.

### System / Feature Tests

- Use scenario titles that describe success and failure paths.
- DO NOT use scenario titles that add no information (such as "successfully") or repeat the feature title.
- Test a happy path and one less-happy path — test all other paths with unit or integration tests.
- Test what is displayed on the page, not the internals of ActiveRecord models (for example, assert attributes appear on the page rather than checking `Model.count`).
- When a test must assert backend or model state after a UI action, first wait for a visible success indicator (`have_content`, `have_current_path`, `have_css`) and only then call `model.reload` — reading model state immediately after a Capybara action races the request.
- Confirm the page has reached the expected state with a positive matcher before the next interaction, assertion, database read, or navigation.
- NEVER use `wait_for_requests` or `wait_for_all_requests` in feature specs — the `RSpec/AvoidWaitForRequests` cop prohibits both; they wait only until no tracked request is in flight (a request can trigger another and the poll can run between the two) and they do not wait for Vue re-renders, redirects, async follow-up writes, or browser-initiated downloads.
- DO NOT add exclusions to `.rubocop_todo/rspec/avoid_wait_for_requests.yml` or disable the `RSpec/AvoidWaitForRequests` cop inline; replace the helper with a page-specific waiting matcher, or a narrowly targeted `wait_for` condition when no visible outcome exists.
- Use `have_no_link` / `have_no_*` (negative Capybara matchers) for absence checks — they return immediately when the element is absent; DO NOT use `expect(page.has_link?(...)).to be(false)` which waits the full timeout.
- Use `have_no_testid('<id>')` (not `not_to have_testid`) to assert a `data-testid` element is absent.
- Use `wait: 0` only in conditional logic inside a region you have already confirmed is loaded; DO NOT use it for regular absence assertions.
- Query by element text label rather than by ID, class name, or `data-testid` where possible; use `within` with `data-testid` only for scoping to a container.
- Use specific Capybara actions (`click_button`, `click_link`, `fill_in`, `select`, `check`, `choose`, `attach_file`) rather than `find(...).click`.
- Use specific Capybara finders (`find_button`, `find_link`, `find_field`) rather than generic `find`; use `find_by_testid` only when no semantic finder applies.
- DO NOT use `all()` with `.first` or block iteration to filter elements — use `find()` or a CSS child selector with `.ancestor()` instead.
- Use specific Capybara matchers (`have_button`, `have_link`, `have_field`, `have_select`, `have_text`, `have_current_path`, `have_title`) rather than generic `have_css` where possible.
- Use `within_modal` helper to interact with GitLab UI modals; use `accept_gl_confirm` for confirmation modals that only need to be accepted.
- Wait for a modal or other animated container to finish its open transition (for example `expect(page).to have_css('.modal.show')`) before interacting with controls inside it — components can disable their controls while transitioning.
- Use `be_axe_clean` matcher to run automated accessibility testing in feature tests.
- Call the same externalizing method (for example, `_('...')`) in RSpec expectations against externalized content
- Assert on a stable end-state (such as a status text or alert message) after an asynchronous mutation — DO NOT assert on a button's label or `disabled` state to synchronize, as controls pass through transient loading states before settling.
- Use the `wait_for` helper (from `spec/support/helpers/wait_helpers.rb`) only as a last resort when there is no visible UI outcome to assert on (for example, browser-initiated downloads or interactions that must be retried).
- Pass a longer `polling_interval` to `wait_for` for database-backed conditions (it polls every 0.01 seconds by default) and raise `max_wait_time` only when the operation genuinely needs more time.
- Assert with a waiting Capybara matcher (`have_field`, `have_selector`, `have_content`) rather than reading a value directly from an element (`find(...).value`, `find(...).text`, `all(...).count`) or from the session (`page.current_url`) — direct reads capture state at that exact moment and race asynchronous updates; assert a page-specific element before reading `page.current_url`.
- DO NOT assert `expect(find(selector).visible?).to be(true)` — `find` already waits for a visible element, so the assertion cannot verify a later update; use a waiting matcher such as `have_selector(..., exact_text: ...)` for the state you need.
- Use the `:enable_admin_mode` RSpec metadata tag to activate admin mode in specs; DO NOT use `enable_admin_mode!(admin, use_ui: true)` — it is slow and race-prone.
- Wrap both the triggering UI action and the assertion on its visible outcome inside `perform_enqueued_jobs` when testing delayed mail delivery — wrapping only the click can end the block before the AJAX request enqueues the job.
- Put a page or component readiness assertion in the shared example rather than repeating it in every caller, so it becomes the synchronization contract for all consumers.
- In nested `:js` feature spec contexts that need different setup before a page visit, keep a single `sign_in` and a single `visit` in the outermost `before` block and override only the relevant `let` in nested contexts — DO NOT call `sign_in` after a page has already been visited (the `Warden.on_next_request` injection can be consumed by a background request) and DO NOT call `visit` a second time on the same URL (it reloads the page and slows the spec).

### View Specs

- Scope view specs to rendered HTML output using matchers such as `have_content`, `have_css`, `have_selector`, and `have_link`; DO NOT assert on internal Ruby state or return values of view helper methods.
- Use `build_stubbed` instead of `create` in view spec setup unless the spec genuinely requires persisted state; use `assign` for instance variables and `allow(view).to receive(...)` to stub helper methods.
- DO NOT include `ActiveRecord::QueryRecorder` or `exceed_query_limit` assertions in view specs — query performance belongs in request or controller specs.
- DO NOT use deep service-object mocking chains such as `receive_message_chain` in view specs.

### Helper Specs

- Use `build_stubbed` in `spec/helpers/` and `ee/spec/helpers/` when the helper only reads attributes, identifiers, or paths; supply attributes usually assigned on save (such as `iid:`) and required associations (such as `source_project:`), or use `:with_namespace` for a stubbed user that needs a namespace.
- Stub a lookup that is outside the behavior under test to return an in-memory object (for example, stub `Appearance.current` to return `build_stubbed(:appearance)`); keep real records when the lookup or persisted relationship is what the test verifies.
- Check unnecessary persistence with `RSpec/FactoryBot/AvoidCreate`; when removing an entry from `.rubocop_todo/rspec/factory_bot/avoid_create.yml`, check all `AvoidCreate` offenses in the file first and preserve genuine persistence requirements.
- Keep `create` when the behavior under test saves the record (for example, `user.feed_token` can save the user).

### Rake Task Tests

- Use RSpec metadata tag `type: :task` or place specs in `spec/tasks/` to automatically include `RakeHelpers`.
- Use the `run_rake_task('<namespace>:<task>')` helper (from `RakeHelpers`) to execute the task under test.
- Use `:silence_stdout` to redirect `$stdout`; use `:silence_output` to silence both `$stdout` and `$stderr`.

### Time-Sensitive Tests

- Use `ActiveSupport::Testing::TimeHelpers` (`travel_to`, `freeze_time`) for any test that exercises time-sensitive behavior
- Give records distinct timestamps when a test orders by a timestamp column (use `travel_to` with explicit offsets) — equal timestamps produce non-deterministic ordering.
- DO NOT hardcode future-date constants in specs that gate behavior on "today" — use `travel_to` or compute the date relative to `Time.current`.
- Use `:freeze_time` or `time_travel_to:` RSpec metadata tags to reduce boilerplate for time-frozen specs
- Call `.reload` on objects after database writes when comparing timestamps — Active Record timestamps may have higher precision than PostgreSQL's microsecond resolution, causing equality checks to fail.

### Pristine Test Environments

- DO NOT rely on the value of an ID or any other sequence-generated column across specs
- Mark specs that make direct Redis calls with `:clean_gitlab_redis_cache`, `:clean_gitlab_redis_shared_state`, or `:clean_gitlab_redis_queues` as appropriate.
- Use the `:sidekiq_inline` trait when a test requires Sidekiq to actually process jobs; fix tests tagged `:sidekiq_might_not_need_inline` to not rely on job processing, or change the tag to `:sidekiq_inline` when processing is expected.
- Use `perform_enqueued_jobs` only for testing delayed mail deliveries (Sidekiq workers do not inherit from `ApplicationJob` / `ActiveJob::Base`).
- Use `stub_const` to modify constants in specs (ensures the change is rolled back); use `stub_env` to modify `ENV`.
- DO NOT modify global variables, class or module instance variables, or class variables in specs; prefer expectations or dependency injection with stubs, and when unavoidable, restore the value in an `around` block with `ensure`.
- Use `:permit_dns` to bypass universal DNS stubbing when a test genuinely requires DNS resolution.
- Mark Elasticsearch specs with `:elastic` or `:elastic_delete_by_query` metadata; use `:elastic_clean` only when the other traits cause issues (it is significantly slower)
- Tag every spec that needs a running Elasticsearch cluster with an Elasticsearch metadata tag (`:elastic`, `:elastic_delete_by_query`, `:elastic_clean`, `:elasticsearch_settings_enabled`, `:elastic_helpers`, `:elasticsearch_adapter`) — the regular `rspec-ee` jobs skip these tags and start no Elasticsearch service, and only the `rspec-ee * es9` jobs run them. Add `:elastic_helpers` to the top-level `describe` when a spec gets the tags only from shared examples (the predictive pipeline can skip it otherwise), and add any new Elasticsearch metadata tag to `Quality::EsServiceTags::ALL` in `tooling/quality/es_service_tags.rb`.
- Use `stub_ee_application_setting(elasticsearch_search: true, elasticsearch_indexing: true)` to enable Elasticsearch in specs; call `ensure_elasticsearch_index!` after loading data to make it searchable.
- Add the `:prometheus` tag to RSpec tests that exercise Prometheus metrics to ensure metrics are reset before each example.
- Use `stub_file_read` / `expect_file_read` helpers to stub `File.read`; DO NOT stub `File.read` globally without also calling the original for other paths.
- DO NOT specify a `path` override on `:legacy_storage` projects — the default path includes the project ID and avoids repository conflicts between specs.
- Use `:disable_rate_limiter` when a single test triggers rate limiting; use `:clean_gitlab_redis_rate_limiting` when rate limiting is triggered across multiple examples in a feature spec using `:js`.
- Tag an example or context with `:verify_workhorse_jwt` only when the test asserts the Workhorse JWT enforcement boundary itself (for example, a `403 Forbidden` response when the header is absent); DO NOT apply it to ordinary tests — auto-injection covers them.

### Matchers and Assertions

- Place custom matchers under `spec/support/matchers/`; use a subfolder only when the matcher applies to a single type of spec.
- Use `have_gitlab_http_status` (with named status symbols like `:ok`, `:no_content`) instead of `have_http_status` or `expect(response.status).to` — it shows the response body on mismatch.
- Use `be_like_time` or `be_within` when comparing timestamps from the database to Ruby `Time` objects (precision differs between OS and PostgreSQL).
- Use `match_schema` / `match_response_schema` to validate JSON responses against a JSON schema.
- Use `be_valid_json` to validate that a string parses as JSON; combine with `match_schema` using `.and`.
- Use `be_one_of(collection)` to assert a value is included in a collection (the inverse of `include`).
- Use `expect_snowplow_event` to assert legacy Snowplow tracking calls (catches runtime type-check errors); use `expect_no_snowplow_event` with at least a `category` argument to avoid flakiness.
- Use `match_snowplow_context_schema` to validate Snowplow context against a JSON schema in `spec/fixtures/product_intelligence/`.
- DO NOT assert N+1 or query counts in feature (`:js`) specs — put `QueryRecorder` and `exceed_query_limit` assertions in request or controller specs; prime the baseline with a warmup request when the first call lazily loads caches.
- Use `Gitlab::GitalyClient.get_request_count` to assert the number of Gitaly requests made by a block of code.

### Shared Examples and Helpers

- Declare shared contexts or shared examples used by only one spec file inline in that file.
- Place shared examples used within a single bounded context in that context's directory structure; place shared examples used across multiple bounded contexts under `spec/support/shared_*`. Exception: place shared examples covering core behavior for a CE spec and its EE mirror in `spec/support/shared_examples/` so both test suites load them.
- DO NOT change RSpec configuration inside helpers modules — add `config.include` calls in `spec/spec_helper.rb` or scope them with type modifiers.
- Place helper modules under `spec/support/helpers/`, following Rails naming conventions (`spec/support/helpers/` is the root).
- Place RSpec configuration files under `spec/support/`, one file per domain.
- DO NOT define a shared example in one spec file and use it from another — RSpec loads only the spec files in the current run, so the shared example is unresolved whenever the defining file is not part of the run.
- Use `it_behaves_like` in both a CE spec and its EE mirror; wrap only license-gated EE cases in `stub_licensed_features`.
- Before moving a shared example into `spec/support/shared_examples/`, check for another top-level `RSpec.shared_examples` with the same name; rename one before moving it because RSpec silently overwrites the earlier definition.

### Test Order and Flakiness

- Ensure new spec files can run in random order; check order dependency with `scripts/rspec_check_order_dependence spec/path/to/spec.rb` and remove the file from `rspec_order_todo.yml` once it passes.
- DO NOT make specs depend on test execution order — use `rspec --bisect` to identify order-dependent failures.

### Ruby Constants in Tests

- Test the behavior that depends on a constant rather than the value of the constant itself; DO NOT write tests that merely repeat the constant's values.

### Branch Coverage

- For conditional logic (`||`, `&&`, `if/else`, `case`), verify each branch has test coverage
- For helper methods, ensure unit specs exist (not just integration coverage)
- For ActiveRecord callbacks (`before_validation`, `before_save`), ensure unit specs test the callback behavior specifically

### Edge Case Coverage

- Flag missing edge case coverage for:
  - Nil/empty values
  - Boundary conditions
  - Fallback logic (`||` operators)
  - Error states

### Feature Flags in Tests

- All feature flags are enabled by default in the test environment (regardless of the `default_enabled:` value in the YAML definition), so DO NOT stub a flag to `true` to reach its enabled path — the only exception is a flag explicitly disabled in `spec/spec_helper.rb`, where stubbing to `true` is warranted
- Use `stub_feature_flags(flag: false)` to test the disabled code path

### Spec File Paths

- DO NOT create a new spec file in a subdirectory when a spec already exists at the canonical path (e.g., modify `spec/requests/api/pages_spec.rb`, DO NOT create `spec/requests/api/pages/pages_spec.rb`)
- DO NOT remove existing shared examples when adding or fixing coverage; extend them or add new examples alongside

### Test Design

- Use shared examples to reduce duplication across specs
- Write error-handling tests for security-sensitive operations
- Write input-validation tests for user-facing endpoints
- Follow the testing pyramid: most tests at the unit level, fewer at the integration/system level

### Deterministic Assertions

- When asserting on a collection where order does not matter, use `match_array` instead of `eq` or `match` to avoid dataset-specific flakiness
- DO NOT call `.first`, `.last`, or `.take` on an ActiveRecord relation without an explicit `.order(...)` — PostgreSQL does not guarantee row order without ORDER BY, which causes dataset-specific flaky tests
- When using `Faker` or random values, ensure the test handles any value the generator can produce; if the test depends on a specific format, use a hardcoded value instead

## Authoritative sources

For the full picture, see:

- doc/development/testing_guide/_index.md
- doc/development/testing_guide/best_practices.md
- doc/development/testing_guide/testing_levels.md
- doc/development/testing_guide/testing_rake_tasks.md
- doc/development/testing_guide/unhealthy_tests.md

