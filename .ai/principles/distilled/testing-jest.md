---
source_checksum: 5eea28cf9cbb2a85
distilled_at_sha: aaf3967a4fe590e54615cf25852b208757c3a290
---
<!-- Auto-generated from docs.gitlab.com by gitlab-ai-principles-distiller — do not edit manually -->

# Frontend Testing Principles

## Checklist

### Test Coverage

- Write unit and feature tests for all new features.
- Write regression tests for bug fixes to prevent recurrence.

### What to Test

- DO NOT test Vue library internals (computed props, reactivity); test rendered template output instead.
- DO NOT test that mocks work; use mocks to support tests, not as the target of assertions.
- DO NOT use imported constants in assertions; use explicit literal values instead.
- Prefer testing components as close to the user's flow as possible (trigger DOM events, validate markup changes).
- DO NOT assert against `wrapper.vm` properties; assert against component behavior through side effects: rendered HTML/components, API calls, etc.

### DOM Querying

- Use `findByRole` (DOM Testing Library) as the primary query method to enforce accessibility.
- Use `findComponent(FooComponent)` or `find('input[name=foo]')` or `find('[data-testid="..."]')` for unit tests.
- DO NOT use template refs (`wrapper.find({ ref: 'foo' })`) or any CSS classes (including `.js-*`) for test queries.
- Use `kebab-case` for `data-testid` attribute values.
- DO NOT add `.js-*` classes solely for testing purposes.

### Naming Conventions

- Name unit/component test files `${componentName}_spec.js`.
- Use the method name directly (without `#` or `.` prefix) as the `describe` block name when testing specific methods.

### Promises and Async

- Make all Promise-based tests asynchronous using `async/await` or by returning the Promise.
- DO NOT use `done` or `done.fail` callbacks when working with Promises.
- DO NOT leave Promise rejections unhandled in tests.
- Use `await nextTick()` to wait for Vue re-renders.
- Use `await waitForPromises()` when Promises are triggered in synchronous lifecycle hooks.
- DO NOT use `setTimeout` or `setImmediate` for waiting in tests; use `jest.runAllTimers`, `jest.runOnlyPendingTimers`, or Promise-based helpers instead.

### Time Manipulation

- Use `jest.runAllTimers` or `jest.runOnlyPendingTimers` instead of real timers; Jest uses fake timers by default.
- Use `useFakeDate` helper (not inline `Date` manipulation) to change the fake date within a `describe` block.
- DO NOT call `useFakeDate` or `useRealDate` inside `it`, `beforeEach`, or `beforeAll` blocks.
- Use `useRealDate` helper when real `Date` behavior is required.
- Use `setWindowLocation` helper to set `window.location.href` in tests.
- Use `useMockLocationHelper` when asserting that `window.location` methods were called.

### Test Isolation

- Set up component in `beforeEach`; use `afterEach` to null out Apollo/store references.
- Test that event listeners and timeouts are cleared when a component is destroyed (`beforeDestroy`/`beforeUnmount`).
- Modify `gon`/`window.gon` directly in `beforeEach` for tests that depend on it; it resets automatically between tests.

### Jest Matchers

- Use `toBe` (not `toEqual`) when comparing primitive values.
- Use specific matchers (`toHaveLength`, `toBeUndefined`, etc.) over generic ones for clearer error messages.
- DO NOT use `toBeTruthy` or `toBeFalsy`; use exact matchers instead.
- DO NOT use `toBeDefined` to assert element existence; use `.exists()).toBe(true)` instead.

### Mocking

- DO NOT use manual mocks (`__mocks__/` next to source) for non-`node_modules` modules; place them in `spec/frontend/__helpers__/mocks` instead.
- DO NOT use manual mocks when a mock is only needed by a few specs; use `jest.mock(..)` in the relevant spec file instead.
- Keep mocks short and focused; add a top-level comment explaining why the mock is necessary.
- Place manual mocks for `node_modules` packages in `spec/frontend/__mocks__`.

### Apollo / Local-only Queries

- Map resolvers to queries/mutations when creating the wrapper for `@client` directive tests.
- Pass four arguments to resolver assertions: `{}`, input variables object, `expect.anything()`, `expect.anything()`.

### Data-driven Tests

- Use `it.each` / `describe.each` for parameterized tests to reduce repetition.
- Use array block syntax (not template literal block) when pretty-printed output is needed (for example, empty strings, nested objects).

### Non-determinism

- Ensure test collaborators (Axios, Apollo, Date) behave consistently; use fakes/mocks for non-deterministic globals.
- DO NOT create the test subject more than once within a single test.
- Use `jest.spyOn(Math, 'random').mockReturnValue(...)` when the subject depends on `Math.random`.

### Console Warnings and Errors

- Ensure tests fail on unexpected `console.error` or `console.warn` calls.
- Use `ignoreConsoleMessages` helper sparingly and only when absolutely necessary for test maintainability.
- In the frontend integration lane, a test fails on any recorded console call even when application or Apollo code catches the error; to allow an expected message, add the spec file to a category in `ee/spec/frontend/integration/console_ignores.js` (add a new category with a pattern and a reason if none fits).

### Snapshots

- Use snapshot tests only when other methods (VTU element assertions) do not cover the use case.
- DO NOT use snapshots to assert component logic, predict data structures, or test UI elements from external libraries (for example, GitLab UI).
- Treat snapshot files as code; review and understand their content.
- Prefer explicit VTU assertions (`.exists()`, `.text()`, element counts) over snapshots for element visibility, text presence, and complex HTML.

### Frontend Integration Tests

- Default to frontend integration tests (`ee/spec/frontend/integration/`, EE-only) over Capybara feature tests, including for rendering recorded unlicensed payloads; use Capybara when real backend state, navigation across server-rendered pages, server-side validations, multi-Vue-app behavior on the same page, or backend license enforcement are required. DO NOT place integration test files under `spec/frontend/integration/` — ESLint enforces EE-only placement and fails CI on violations.
- Keep a Capybara test when the database change is what the test must prove. If a database assertion only stands in for visible behavior, assert the UI result before moving the test to frontend integration. Keep Capybara whenever authorization, backend state that fixtures cannot represent, or navigation across server-rendered pages requires it.
- Run `tooling/bin/fe_test_janitor <spec_file_or_directory>` to find Capybara migration candidates. Treat its `migrate`, `reframe`, `keep`, and `partial` labels as suggestions, and verify each against the source guidance before moving a test.
- Use `fullMount` from `test_helpers.js` (wraps `mount` and attaches to `document.body`) to mount the root component with the real `apolloProvider`.
- Use `waitFor` from `@testing-library/dom` after actions that trigger API calls; boot the app in `setupBeforeEach` (every wait inside it, including waits inside helpers it calls, gets a longer timeout than test bodies), and keep waits in test bodies under two seconds (slower waits are logged as `[integration] slow wait` and listed at the end of a `yarn jest:integration` run and in the merge request test summary comment). A slow wait or slow setup wait in a spec your merge request changes fails the `jest-integration` jobs unless the spec is listed in `ee/spec/frontend/integration/helpers/slow_wait_allowlist.txt`; remove a spec from that file when you fix it and DO NOT add specs to it.
- Investigate `ProjectedSlowWaitError` before changing timeouts: a local wait outside `setupBeforeEach` fails above two projected CI seconds (nine times CPU time plus idle time), unless the spec is allowlisted. Diagnose with one spec file at a time; a full local run can fail more waits. Set `JEST_INTEGRATION_FAIL_ON_SLOW=0` for one run to log projected slow waits instead.
- Put the boot (mounting and waiting for the page to be ready) in `setupBeforeEach`; DO NOT nest a `setupBeforeEach` below another one or use two in the same block (ESLint flags both). Use `beforeEach` for hooks below the boot; they get the regular wait budget.
- When a wait is logged as `[integration] slow wait` or fails with `ProjectedSlowWaitError`, find out why it is slow first; if it covers the boot, move the boot (opening a view, loading data) into `setupBeforeEach`. DO NOT move the action under test into `setupBeforeEach` to escape the regular budget. Exception: when a wait outside `setupBeforeEach` cannot be made faster, pass an explicit `timeout` and disable the ESLint rule on that line with the reason (the wait is still logged).
- If a view is opened after the app has booted and the assertion depends on that view, open it and wait for it in a nested `describe` with a regular `beforeEach`. Keep the assertion in the test body.
- Use native DOM APIs for all interactions and assertions in integration tests; DO NOT use VTU wrapper methods (`wrapper.find()`, `wrapper.trigger()`, `wrapper.text()`, etc.).
- Use `screen.queryByTestId` / `screen.queryAllByTestId` (re-exported by `test_helpers.js`) instead of `document.querySelector` for `data-testid` lookups; reserve raw `querySelector` for scoping inside an already-found element or selectors Testing Library cannot express.
- Scope polled queries (`waitFor`/`waitForElement` finders) with `within` on a container found by test ID, and null-guard the container; DO NOT poll unscoped `ByRole` queries in a `fullMount`. Use role queries for one-shot assertions, and query portaled content (`GlModal`, dropdowns, tooltips) from `screen`.
- DO NOT key finders off an accessible name that changes with state; address the element once (for example by test ID) and read state from ARIA attributes.
- DO NOT mock child components in frontend integration tests.
- Reset the Apollo cache in `beforeEach` to prevent state leakage between tests.
- DO NOT add `afterEach` cleanup for wrapper destruction or Apollo client teardown in integration test files; `test_setup.js` handles this globally. Exception: add your own `afterEach` for state the harness cannot reach (e.g. websocket, workflow stream, and panel storage teardown, such as `teardownDuoChatTest` in the `ai_duo_panel` specs).
- Pass apps booted by a real page bootstrap function (not mounted with `fullMount`) to `registerBootstrappedApp` from `test_helpers.js` so the harness unmounts them and clears their Apollo cache; when the app renders panel actions with `PanelActionsPortal`, create its mount element with `createPaneledPage`.
- DO NOT add `server.listen`, `server.resetHandlers`, or `server.close` in individual integration test files; `setupIntegrationTests` in `server.js` manages the server lifecycle.
- Use `setFeatureFlags` and `setLicensedFeatures` from `setup_utils` before mounting to enable feature flags and licensed features; DO NOT pass `glFeatures`/`glLicensedFeatures` through `provide` or assign `window.gon.licensed_features` directly.
- Add a handler for every GraphQL operation and REST `GET` request that the test makes. A missing handler returns 400 and fails the test with a list of missing operations after the test. Other unmatched HTTP methods fail through MSW `onUnhandledRequest`, which `setupIntegrationTests` sets to `error`.
- Place feature handler files in `<feature>/handlers.js` and register them in the top-level `handlers.js`.
- Use `assignRouter` from `test_helpers.js` to create a router; DO NOT call router factory functions directly or push routes manually.
- Use `loadFixturesMap` from `fixture_utils.js` to auto-load fixtures from a directory and map them to operation names by `camelCase` conversion.
- Add EE-suffixed or otherwise mismatched operation names to `OPERATION_NAME_OVERRIDES` in the handler file.
- Export new shared test helpers from `helpers/test_helpers.js` and import them explicitly in each spec that uses them (e.g. `import { waitForElement } from 'ee_jest/integration/helpers/test_helpers';`); DO NOT rely on helpers being available as globals.
- Name fixture files so that the `camelCase`-converted filename matches the GraphQL operation name (for example, `get_work_item_state_counts.query.graphql.json` maps to `getWorkItemStateCounts`).
- Place integration fixture generators in `ee/spec/frontend/fixtures/`; generate their JSON output to `tmp/tests/frontend/fixtures-ee/graphql/` by running the fixture spec (`bundle exec rspec ee/spec/frontend/fixtures/<file>.rb`).
- Use `snapshotRequests` and `expectGraphQLCalls` from `operation_helpers.js` to assert Apollo cache integrity and verify that mutations do not trigger unwanted network calls.
- Run all frontend integration tests with `yarn jest:integration`; in CI, tier-1 and tier-2 merge request pipelines run only specs related to the changed files, while tier-3 pipelines and `master` run the full suite.
- Declare fixture variants using `defineFixtureVariants({ query, variants })` in a file at `ee/spec/frontend/integration/<feature>/fixture_variants/<query>.js`; always include a `BASE` key. Build variants with `setFixtureData`, `setFixtureErrors`, or `setFixtureItemsCount` from `fixture_utils.js` — each helper deep-clones its input, so DO NOT clone or mutate the imported fixture directly.
- Use `defineRestFixtureVariants({ query, variants })` for REST endpoint variants (raw JSON bodies; `query` is only a registry key); set the variant file's default export as the endpoint descriptor's `variants` property instead of `response`, and activate it in the spec with `setQueryVariant`. DO NOT derive a REST response from which GraphQL variant is active.
- Use `respond({ status, body, headers })` from `fixture_variant_schema` only to answer with a non-200 status or to add headers (a fixture, variant, or handler result is already served as a 200 without wrapping); in a GraphQL feature resolver, return the handler's result as is and DO NOT pass it through `HttpResponse.json` (it turns a `respond()` value into a 200 with the object as the body). Use `setFixtureErrors` when the GraphQL API ran and rejected the operation (still a 200 with `errors`); use `respond()` when the request itself fails. DO NOT register a `server.use` handler only to change a response status.
- Use `createFixturePaginator` from `fixture_utils.js` (created once per connection at module level, called on every request) with an item-count variant (for example, `setFixtureItemsCount` with `itemCount: 51`) to test pagination without recording each page; prefer recorded page fixtures when the test depends on what Rails returns for a specific page.
- Use the fixture paginator only for GraphQL connections. For REST pagination, register a `server.use` handler in the spec that slices the rows and sets the cursor headers the client reads; a REST fixture alone serves one fixed response and fixed headers.
- Activate a fixture variant in a test with `setQueryVariant(queryConstant).<variantKey>()` (for example, `.empty()` for `EMPTY`); the active variant resets to `BASE` automatically in `afterEach`.
- Generate a manifest of registered queries and variant keys with `yarn integration:variants` (writes to `tmp/tests/frontend/integration_variants.manifest.json`); use it to discover which variants exist for which queries.
- Import variant files as side-effect imports in the feature handler (not in the spec) so that `defineFixtureVariants` registers the query at module load time; keep one variant file per `query` name (declaring the same `query` in two variant files throws).
- Use `getActiveVariant('operationName') ?? defaultFixture` in handlers so the handler's own default fixture is served when no variant is active.
- To test a license-gated feature's unlicensed state, record a real fixture with the feature stubbed off (`stub_licensed_features(licensed_features.merge(feature: false))`), register it as a named variant, and activate it in the spec; pair the negative assertion with a positive one confirming the expected state was reached.
- Record a combined fixture as a single variant when a scenario needs several features unlicensed at once (only one variant is active per operation); activate variants for every response feeding the component (including REST payloads and alternate operation keys a handler branches to) so another response does not reintroduce the data.
- DO NOT test polling in a frontend integration test (it runs on real timers, so every poll costs the full interval); test the poll interval and the logic that starts, pauses, and stops polling in a unit or component test with fake timers.
- When the page under test polls in the background, DO NOT wait for a poll (for example, by switching a variant mid-test with `setQueryVariant`); choose a fixture already in the state you assert on, assert mutation results right after the action (a poll returns the recorded fixture and overwrites the Apollo cache), and DO NOT list a polled query in the `forbid` option of `expectGraphQLCalls`. Exception: when the new state must outlast one poll interval, make the handler stateful (the mutation handler sets a variable and the polled query returns a recorded "after" fixture while it is set; the domain mount helper resets it).
- Mount the same root app component that the page entrypoint mounts (the component passed to `new Vue`, `initVueApp`, or `initSimpleApp`), not a child or router page component; a test mounting a child skips the router, app shell, and Apollo root setup and is a component test, not an integration test. Check mounts inside shared helpers such as `test_setup.js` as well.
- To test GraphQL subscriptions, call `waitForAppToSubscribe(operationName)` in `setupBeforeEach` after the mount (many apps subscribe only after their page query loads), call `pushSubscriptionData(operationName, data)` in a nested `beforeEach`, and wait for the result in the DOM in the test; both helpers are exported from `test_helpers.js`, the harness removes every recorded subscription in `afterEach`, and the mock never calls the subscription's `connected` callback.

### Capybara Feature Tests

- Add `:js` to specs or `describe` blocks that require JavaScript execution.
- Assert on a visible element before asserting on backend attributes to confirm the operation has completed; DO NOT use `wait_for_requests` to gate assertions — race conditions can occur when the wait is called before the request is made.
- Keep a Capybara test that checks the database (`.reload`, `Model.count`) in Capybara when the database change is the point of the test; when the check only stands in for what the user sees, assert the UI result instead (and the test may move to a frontend integration test).
- Use Rails route helpers (for example, `project_pipeline_path`) instead of hardcoded URL strings.
- Stub feature flags explicitly in a `before do` block when testing the disabled state: `stub_feature_flags(my_feature_flag: false)`.
- DO NOT stub feature flags to `true`; they are enabled by default in the test environment.
- Use `expect_page_to_have_no_console_errors` in an `after` block to assert no unexpected browser console errors.
- Fix browser console errors that fail `:js` specs with `BrowserConsoleError`; when it cannot be fixed in the same MR, add an entry (with `message`, `specs`, and the tracking `issue` URL) to `spec/support/browser_console_allowlist.yml` and remove the entry when the error is fixed.
- Prefer `data-testid` selectors over CSS class selectors; use `.js-*` or CSS class selectors only as a last resort.
- Group back-to-back expectations using `:aggregate_failures`.

### Test Fixtures

- Import JSON/HTML fixtures using the `test_fixtures` alias.
- Generate fixtures with `bin/rake frontend:fixtures` or `bin/rspec spec/frontend/fixtures/<file>.rb` (see Frontend Integration Tests for integration-specific fixture generation).
- Place CE fixture generators in `spec/frontend/fixtures/` and EE fixture generators in `ee/spec/frontend/fixtures/`.
- For fixtures from an unmerged branch, run the manual `upload-frontend-fixtures-on-demand` job, then run `scripts/frontend/download_fixtures.sh --branch <fetched-ref>` or `scripts/frontend/download_fixtures.sh --pipeline <pipeline-id>`.

### Test Helpers

- Place new test helpers in `spec/frontend/__helpers__`.
- Use `testAction` helper (object argument form) for testing Vuex actions.
- Use `waitFor(url, callback)` or `waitForAll(callback)` from the Axios mock helper when no direct Promise handle is available.
- Use `shallowMountExtended` or `mountExtended` to access DOM Testing Library queries (`findByTestId`, `findByRole`, etc.) on VTU wrappers; single-result `find*` finders return extended wrappers, so lookups chain (for example, `wrapper.findByTestId('a').findComponentByTestId('b')`), while `findAll*` variants return a plain `WrapperArray`.

### Jest Timeout

- Eagerly import async-loaded modules in the spec file to force Jest to transpile and cache them at compile time, preventing runtime timeout errors.
- DO NOT disregard test timeouts; investigate whether the async import reflects a real production bundle issue.

### Path Helpers

- Do not mock JavaScript path helpers imported from `app/assets/javascripts/lib/utils/path_helpers` or `ee/app/assets/javascripts/lib/utils/path_helpers` in Jest tests. You can assume that `gon.organization_path` and `gon.data_context_organization_path` are both `undefined`, so generated paths are never nested under `/o/:organization_path/`, and that `window.gon?.relative_url_root` will be `''` in Jest tests. There may be existing tests for the `relative_url_root` functionality, for these you can use `useConfigurePathHelpers` in `spec/frontend/__helpers__/configure_path_helpers.js`.

### Test structure

Follow BDD (Behavior-Driven Development) conventions: use `describe` blocks to define the context or state the system is in, `it` blocks to declare the specific behavior being verified, and `beforeEach` to set up shared state. Group related tests together under a shared `describe` block.

```js
// Bad
it('does Y when X', () => { ... })
```

```js
// Good
describe('when X', () => {
  beforeEach(() => { /* set up X */ });
  it('does Y', () => { ... });
});
```

- Perform the setup a `describe` block's name promises (including mounting the component and context such as a signed-in user) in that block's `beforeEach`, not in each `it`.
- When "when X" appears inside an `it` block description, extract the condition into its own `describe` block with a `beforeEach` that performs the setup; DO NOT re-create the component inside an `it` block when an outer `beforeEach` already does so — move it into its own `describe` with dedicated setup instead.

## Authoritative sources

For the full picture, see:

- doc/development/testing_guide/frontend_testing.md

