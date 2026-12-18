---
source_checksum: 3bcb56674f824ae5
distilled_at_sha: aaf3967a4fe590e54615cf25852b208757c3a290
---
<!-- Auto-generated from docs.gitlab.com by gitlab-ai-principles-distiller — do not edit manually -->

# Frontend Integration Tests Principles

## Checklist

### Location (EE-only)

- Place all frontend integration specs and harness files under
  `ee/spec/frontend/integration/`. The CE path
  `spec/frontend/integration/` is intentionally empty and blocked by ESLint.
- DO NOT use frontend integration tests to verify backend license enforcement;
  MSW intercepts the network requests. Use Capybara for enforcement tests.
  Exception: use frontend integration tests to verify rendering of recorded
  unlicensed payloads.

### Running Frontend Integration Tests

- Run with `yarn jest:integration`; DO NOT run with the default `yarn jest`.

### Handler Registration

- Place a feature's handlers in a per-feature subdirectory module
  (e.g. `work_items/handlers.js`) and register them in the top-level
  `handlers.js` via `featureHandlers`/`restEndpoints`.
- Export new shared test helpers from `helpers/test_helpers.js`, and import
  the helpers a spec uses explicitly (e.g.
  `import { waitForElement } from 'ee_jest/integration/helpers/test_helpers';`).
  DO NOT rely on helpers being available as globals.

### Mounting

- If a feature suite provides its own mount helper in `test_support/`, use
  that instead of calling `fullMount` directly. The helper wires in the
  feature's required configuration and provide values, which `fullMount`
  alone does not know about.
- Feature mount helpers must wrap `fullMount`, not replace it. DO NOT
  reimplement mounting logic in a feature helper, and DO NOT mount with
  `shallowMountExtended` or `mountExtended`.
- Example: the AI Duo Panel suite's `mountAISidebar` and
  `mountDuoAgenticChatStateManager` (in
  `ee/spec/frontend/integration/ai_duo_panel/test_support/`) both call
  `fullMount` internally. See that suite's README for when to use each one.

### Finding Elements & Interactions

- Use `@testing-library/vue` queries to locate elements
- Prefer `screen.queryByTestId('foo')` and `screen.queryAllByTestId('foo')` over
  `document.querySelector('[data-testid="foo"]')` and
  `document.querySelectorAll('[data-testid="foo"]')`; `screen` is available from
  `@testing-library/vue` and the suite's `test_helpers.js`
- Prefer role/label queries (`screen.queryByRole`, `screen.queryByLabelText`)
  for one-shot assertions — they match the way users and assistive technology
  find elements, so they double as an accessibility check (see the
  [query priority guide](https://testing-library.com/docs/queries/about/#priority))
- DO NOT poll an unscoped role query (`waitForElement`/`waitFor` +
  `screen.queryByRole` on the full tree). `ByRole` computes visibility and an
  accessible name for every candidate on every poll tick, which is cripplingly
  slow in a `fullMount`. Address the container by test ID and query the role
  inside it, with a null guard because `within(null)` throws:
  `const form = screen.queryByTestId('x'); return form ? within(form).queryByRole(…) : null;`
- Scoping queries with `within()` to the region under test is good practice
  for any query type in a full mount, but DO NOT scope past a portal boundary
  (`GlModal`, dropdowns, and tooltips render outside their parent) — query
  portaled content from `screen`
- DO NOT key finders off an accessible name that changes with state (for
  example, a toggle that relabels itself): a copy change reads as "element
  missing" instead of "label changed". Address the element by test ID once and
  read state from ARIA attributes (`aria-pressed`, and so on)
- `querySelector` remains acceptable for scoping a search inside an
  already-found element, and for selectors Testing Library cannot express
  (class or ID selectors)
- Drive navigation and state changes through user-facing UI actions (click
  the link or button); DO NOT push routes or call component methods to get
  the app into a state.
- DO NOT spy on or assert against component internals (methods, computed
  props); assert against rendered output instead.

### Handler Architecture

- Declare `featureHandlers` and `restEndpoints` in `handlers.js`. Pass them to `setupIntegrationTests` from `@gitlab/frontend-tests` in `server.js`. The package registers one `graphql.operation` handler and uses the first matching feature resolver for each operation, including operations in batch requests.
- Ensure every GraphQL operation that fires during a test has a corresponding handler; unhandled operations are recorded and answered with a 400 status — after each test an error lists every operation the test requested that is missing a handler and fails that test; use that list to add the missing operation to the relevant feature handler file.
- In a feature resolver, accept `{ operationName, variables, query }`. Return response data for a match or `null` to try the next resolver. DO NOT build an MSW response in the resolver.
- Declare REST endpoints as plain descriptor objects (`{ method, path, response }`) and set `name` to control the key requests are captured under; a trailing `http.get('*')` handler catches any unmocked GET request and returns a 400.
- Use the missing-operation error after each test to find unmocked GET requests. The fallback records each as `GET <path>`, even if the application ignores the 400 response. Other unmatched HTTP methods fail through MSW `onUnhandledRequest`, which `setupIntegrationTests` sets to `error`.

### Responses with an HTTP Status

- Return plain data from a fixture, variant, or handler for a successful response (served as a 200); DO NOT wrap it in `respond()`. Use `respond({ status, body, headers })` from `ee_jest/integration/core/fixture_variant_schema` only to answer with another status or add headers to one response; `status` is required. It works in a REST variant, the endpoint's `response` or `resolve`, a GraphQL resolver, and a GraphQL variant.
- DO NOT pass a feature resolver's handler result through `HttpResponse.json` from `msw`; return it as is. Otherwise a `respond({ status: 500 })` value (for example a `SERVER_ERROR` variant) is sent as a 200 with a `{ "status": 500 }` body. Check the resolver before adding such a variant.
- Use `setFixtureErrors` when GraphQL ran the operation and rejected it (still a 200 with an `errors` array); use `respond()` when the request itself fails; combine them for a GraphQL error body with a failing status (`respond({ status: 500, body: setFixtureErrors(fixture, ['Boom']) })`).
- DO NOT register a `server.use` handler only to change the status of a response.

### Adding a New Feature Domain

- Create a `<feature>/handlers.js` file that uses `loadFixturesMap` to auto-load fixtures and build the handler; register the resolver in the top-level `handlers.js` by importing it and adding it to `featureHandlers` and `restEndpoints`.
- Generate fixtures by adding an RSpec spec in `ee/spec/frontend/fixtures/` and running it (see Generate Fixtures).

### Generate Fixtures

- Generate integration fixtures by running the RSpec fixture spec (e.g. `bundle exec rspec ee/spec/frontend/fixtures/work_items_integration.rb`); DO NOT hand-write JSON fixture files.
- Add a new fixture by adding a new `it` block to the fixture generator spec — the test name determines the output file path (e.g. `"graphql/work_items/integration/my_query.query.graphql.json"`).
- Follow the fixture naming convention: name fixture files in `snake_case` matching the GraphQL operation name after `camelCase` conversion (e.g. `get_work_item_state_counts.query.graphql.json` maps to operation `getWorkItemStateCounts`).

### Write Feature Handlers

- Use `loadFixturesMap` from `fixture_utils.js` to automatically load all JSON fixtures from a directory and map them to `camelCase` operation name keys; DO NOT manually import each fixture file.
- Add an entry to `OPERATION_NAME_OVERRIDES` in the handler file for any operation name that does not match the derived `camelCase` filename (e.g. EE-suffixed operations like `getWorkItemsFullEE`).
- Spread auto-loaded `fixtures` and `OPERATION_NAME_OVERRIDES` into `FIXTURE_RESPONSES`; use `MUTATION_OPERATION_HANDLERS` for mutations that need dynamic responses based on input variables.
- Combine static and mutation handlers into a single `OPERATION_HANDLERS` map and look up the operation in the resolver function.

### Fixture Variants

- Declare named fixture variants instead of editing handlers when testing a different response shape (error, empty list, flipped flag); place the variant file at `ee/spec/frontend/integration/<feature>/fixture_variants/<query>.js` and call `defineFixtureVariants({ query, variants })` as its default export.
- Use `BASE` as the required default variant key; `BASE` is served unless a test activates another variant.
- Build variants with the three transform helpers from `fixture_utils.js` — `setFixtureData(fixture, lookupKey, value)`, `setFixtureErrors(fixture, ['message'])`, and `setFixtureItemsCount({ fixture, lookupKey, itemCount })` — each deep-clones its input; DO NOT clone or mutate the imported fixture directly.
- Import the variant file as a side-effect import in the feature handler (e.g. `import './fixture_variants/my_query';`), not in the spec — `setQueryVariant` throws `"expected a query constant"` and `activateVariant` throws `"no variants registered for query"` if the variant file has not been imported.
- Activate a variant in a test with `setQueryVariant(queryConstant).variantMethod()` imported from `ee_jest/integration/helpers/setup_utils`; the active variant resets to `BASE` automatically in `afterEach`. When the variant key is a runtime value, use the low-level `activateVariant('operationName', variantKey)` instead.
- In the feature handler, use `getActiveVariant('operationName') ?? defaultFixture` to serve the active variant; `getActiveVariant` returns `null` for `BASE` (not the `BASE` fixture), so the `??` fallback serves the handler's own default. Prefer `??` over `||`.
- DO NOT declare the same `query` name in two different variant files — `defineFixtureVariants` throws `"variants for query X are already registered"` if the same query is registered twice; keep one variant file per query.
- Generate a manifest of all registered queries and variant keys with `yarn integration:variants` (writes to `tmp/tests/frontend/integration_variants.manifest.json`); DO NOT commit the manifest.
- For REST endpoints, use `defineRestFixtureVariants({ query, variants })` from `ee_jest/integration/core/fixture_variant_schema` and set the variant file's default export as the endpoint descriptor's `variants` property instead of `response`; the same `BASE`/UPPER_SNAKE_CASE/`setQueryVariant` rules apply. Keep REST variants separate from GraphQL variants — DO NOT derive a REST response from which GraphQL variant is active; activate each one independently in the spec.

### Paginated Responses

- Use `createFixturePaginator({ lookupKey, variableNames, pageSize, countKey })` from `fixture_utils.js` to serve one page of a connection per request; create it once at module level in the handler and call it on every request with the served fixture and request variables.
- Use the fixture paginator only for GraphQL connections. For REST pagination, register a `server.use` handler in the spec that slices the rows and sets the cursor headers the client reads; a REST fixture alone serves one fixed response and fixed headers.
- Declare the total item count in a variant (e.g. `MANY_PAGES` with `setFixtureItemsCount`) and let the paginator synthesize cursors and `pageInfo`; DO NOT use cursors recorded by Rails with the paginator — it only recognizes cursors it issued itself.
- Prefer recorded page fixtures when the test depends on what Rails returns for a specific page; use the paginator when only the shape of pagination matters.

### Test Unlicensed Feature States

- Record an unlicensed payload by calling `stub_licensed_features` inside the individual `it` block, merging the target feature off onto the existing `licensed_features` set (e.g. `stub_licensed_features(licensed_features.merge(work_item_status: false))`); DO NOT pass a bare hash with only the single feature — that turns every other licensed feature off too.
- Register the recorded unlicensed fixture as a named variant in the query's variant file rather than mutating or stripping down the base fixture with a transform helper; a recording proves what Rails actually returns for an unlicensed namespace.
- Activate the variant in the spec and pair every negative assertion (feature absent) with a positive assertion (a sibling element rendered) to prevent false positives.
- When a scenario needs several features unlicensed at once, record that combination as one fixture and register it as a single variant; queries that are separate operations can each have their own active variant.
- Confirm which handler branch your query takes when a handler branches on a request variable, and register the variant under the operation key that branch reads.
- Ensure every response feeding the same Apollo-cached entity has the unlicensed shape so another list or REST response cannot restore missing data.

### Assert Apollo Cache Integrity

- Use `snapshotRequests()` before an action and `expectGraphQLCalls(baseline, { expect, forbid })` inside `waitFor` after the action to verify that mutations update the Apollo cache without triggering unwanted network calls; import both from `ee_jest/integration/core/operation_helpers`.
- DO NOT match two `snapshotRequests` calls without using `expectGraphQLCalls` — `expectGraphQLCalls` throws a Jest diff on unexpected calls, making debugging easier.
- Use `lastRequestVariables(operationName)` to assert that the correct filter variables were sent; it throws if the operation was never called.
- Reset `capturedRequests` manually in your own test suite if stray operations fire after the global `afterEach` reset has already been called.
- DO NOT list a polled query in the `forbid` option of `expectGraphQLCalls` — a poll can fire inside the assertion window and make the test flaky; forbid only queries that do not poll.

### Test GraphQL Subscriptions

- Push subscription payloads yourself with `pushSubscriptionData(operationName, data)` from `test_helpers.js`; the harness mocks `~/actioncable_consumer`, records each subscription the app opens, and removes every recorded subscription in `afterEach`.
- Call `waitForAppToSubscribe(operationName)` in `setupBeforeEach` after the mount (many apps subscribe only after their page query loads), call `pushSubscriptionData` in a nested `beforeEach`, and wait for the result in the DOM in the test.
- Record the response to any data the app fetches after the payload like any other query fixture. DO NOT rely on the `onSubscriptionConfirmed` context option — the mock never calls the subscription's `connected` callback.

### Write a Test File

- Create a router with `assignRouter` from `test_helpers.js` instead of calling the router factory directly, so `test_setup.js` can reset it between tests; DO NOT push routes manually.
- Mount the root component with `fullMount` from `test_helpers.js` and the real `apolloProvider`; DO NOT use `shallowMountExtended` or `mountExtended` in frontend integration tests.
- Mount the same root app the page entrypoint mounts (the component passed to `new Vue`, `initVueApp`, or `initSimpleApp`), with real child components; DO NOT mount a child or router page component — that skips the router, app shell, and root Apollo setup and makes it a component test. Check which component a new spec mounts, including mounts inside shared helpers such as `test_setup.js`.
- Use `waitFor` from `@testing-library/dom` after actions that trigger API calls; boot the app in `setupBeforeEach` (every wait inside it, including waits inside helpers it calls, gets a longer setup timeout than test bodies). Keep waits in test bodies under two seconds — a longer wait is logged as `[integration] slow wait` and is close to the three second ceiling. Setup waits near their own limit log `[integration] slow setup wait`. A slow wait or slow setup wait in a spec your MR changes fails the `jest-integration` jobs unless the spec is listed in `ee/spec/frontend/integration/helpers/slow_wait_allowlist.txt`; remove a spec from that file when you fix it and DO NOT add specs to it.
- Investigate `ProjectedSlowWaitError` before changing timeouts: a local wait outside `setupBeforeEach` fails above two projected CI seconds (nine times CPU time plus idle time), unless the spec is allowlisted. Diagnose with one spec file at a time; a full local run can fail more waits. Set `JEST_INTEGRATION_FAIL_ON_SLOW=0` for one run to log projected slow waits instead.
- Use `setupBeforeEach` to boot the app and reach its initial ready state. Use a regular `beforeEach` for hooks that run after boot, such as opening a view the assertion depends on. Investigate slow waits before moving boot work into `setupBeforeEach`; DO NOT move the action under test into `setupBeforeEach` to escape the regular wait budget.
- Use at most one `setupBeforeEach` per block and DO NOT nest one below another (ESLint flags both); use `beforeEach` for hooks below the boot — they get the regular budget like test bodies.
- When a wait outside `setupBeforeEach` cannot be made faster, pass an explicit `timeout` and disable the ESLint rule on that line with the reason (the wait is still logged).
- Prefer `findButtonByLabel` or `findButtonContainingText` from `test_helpers.js` over `findButtonByText`; `findButtonByText` computes styles for every candidate button and is slow. Both fast helpers require a `container` argument (unlike `findButtonByText`, which defaults to `document.body`).
- Reset the Apollo cache in `beforeEach` with `apolloProvider.defaultClient.cache.reset()` to prevent state leaking between tests; `test_setup.js` calls `clearMountedApolloStores()` in `beforeEach` to cancel in-flight fetches before each test, so spec files do not need to do anything extra beyond the usual `cache.reset()`.
- Set feature flags before mounting with `setFeatureFlags({ flagName: true })` imported from `ee_jest/integration/helpers/setup_utils`; DO NOT pass `glFeatures` through `provide` — nested components do not receive it. The harness resets `window.gon` before each test, so no cleanup is needed.
- Set licensed features before mounting with `setLicensedFeatures({ featureName: true })` imported from `ee_jest/integration/helpers/setup_utils`; DO NOT pass `glLicensedFeatures` through `provide` and DO NOT assign `window.gon.licensed_features` directly. The harness resets `window.gon` before each test, so no cleanup is needed. This only controls what the frontend reads from `gon`; use a recorded fixture variant for responses that drop fields for an unlicensed namespace (see Test Unlicensed Feature States).
- DO NOT add `afterEach` cleanup for wrapper destruction or Apollo client teardown — the global `test_setup.js` handles router resets, wrapper destroy, and metadata cleanup. Exception: add your own `afterEach` for state the harness cannot reach (e.g. websocket, workflow stream, and panel storage teardown, such as `teardownDuoChatTest` in the `ai_duo_panel` specs).
- DO NOT add `server.listen`, `server.resetHandlers`, or `server.close` calls in individual test files — `setupIntegrationTests` in `server.js` manages the server lifecycle.
- DO NOT mock child components in frontend integration tests; the goal is to test how components work together.
- DO NOT let unexpected `console.error` or `console.warn` calls occur in integration specs — the console watcher records them and fails the test in `afterEach` even when application or Apollo code catches the error. To allow an expected message, add the spec file to a category in `ee/spec/frontend/integration/console_ignores.js`; if no category fits, add a new one with a pattern and a reason.

### Register Apps Booted by Their Page Bootstrap

- Pass the app returned by a page bootstrap function to `registerBootstrappedApp` from `test_helpers.js`; the harness unmounts it and removes its root element in `afterEach`, and clears its Apollo cache in the next `beforeEach`. DO NOT remove the mount element manually in the spec. On the Vue 2 lane only the root element is removed, so content the app renders elsewhere (a modal appended to `body`, a nested app root) is not covered.
- Ensure the bootstrap function returns an app with an exposed Apollo client — registration fails when no app is returned (usually a missing mount element) or when the app exposes no Apollo client (causes stale cache leaking into later tests).
- Create the mount element with `createPaneledPage(testId, html)` from `test_helpers.js` when the app renders panel actions with `PanelActionsPortal`; it adds the `.js-paneled-view` wrapper and portal target and removes the previous page with the same test ID.

### DOM Assertions (Vue-Agnostic)

- After mounting, interact with and assert on the DOM using native DOM APIs; DO NOT use Vue Test Utils wrapper methods (`wrapper.find()`, `wrapper.findComponent()`, `wrapper.trigger()`, `wrapper.text()`, `wrapper.exists()`) in frontend integration tests.
- DO NOT access `vm.$emit()`, `vm.$data`, or any component instance property; DO NOT use `el.__vue__` or `createWrapper()` to obtain a VTU wrapper from a DOM element.
- Use native DOM equivalents: `.querySelector(selector)` instead of `.find(selector)`, `.click()` instead of `.trigger('click')`, `getText(el)` from `test_helpers.js` instead of `.text()`, `.getAttribute('name')` instead of `.attributes('name')`, `!== null` instead of `.exists()`.

### Polling

- DO NOT test polling in a frontend integration test; test the poll interval and the logic that starts, pauses, and stops polling in a unit or component test with fake timers. Integration tests run on real timers, so each awaited poll costs the full interval.
- DO NOT wait for a poll in an integration test (e.g. switching a fixture variant mid-test and waiting for the next poll); choose a fixture already in the state you assert on, and remember the fixture decides whether a conditionally polling page polls at all.
- Assert a mutation's result right after the action, well inside one poll interval — each poll returns the recorded fixture again and overwrites what the mutation wrote to the Apollo cache.
- Make the handler stateful when the new state must outlast one poll interval (the mutation handler sets a variable, the polled query returns a recorded "after" fixture while it is set, and the domain mount helper resets it); record the "after" state as a fixture and DO NOT edit a fixture by hand.

## Authoritative sources

For the full picture, see:

- doc/development/testing_guide/frontend_testing.md

