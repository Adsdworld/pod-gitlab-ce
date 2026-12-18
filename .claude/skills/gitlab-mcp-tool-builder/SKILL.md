---
name: gitlab-mcp-tool-builder
description: "Build a new GraphQL-backed MCP server tool in gitlab-org/gitlab. Use when adding or scaffolding a GitLab Duo Agent Platform MCP tool that follows the app/services/mcp/tools/ *Tool + Graphql*Service pattern — covers GraphQL API discovery, the two-class-plus-registration build recipe, and gotchas. Keywords: MCP tool, MCP server, GraphQL tool, GitLab Duo Agent Platform."
version: 1.32.2
license: MIT
compatibility: opencode
metadata:
  audience: developers
  keywords: MCP tool, MCP server, GraphQL tool, Duo Agent Platform, mcp/tools
  slash-command: enabled
---

# GitLab GraphQL MCP Tool Builder

Build a new **GraphQL-backed MCP server tool** in `gitlab-org/gitlab` — the `*Tool` +
`*Service` pair under `app/services/mcp/tools/`. Scope: GraphQL tools only. Bias to
**minimal, idiomatic change**: copy the closest existing GraphQL tool, swap the
query/variables/schema, register it — don't invent abstractions. Mirror existing
patterns, verify everything against the live schema (never guess field/arg/auth
details), and produce a tool + service + specs that pass `rubocop` and `rspec`.

**Canonical source of truth** (read first; this skill distills them and adds the
gotchas): `doc/development/duo_agent_platform/mcp/_index.md` (tool-proposal process,
versioning, aliases, aggregated tools) and
`doc/development/duo_agent_platform/mcp/graphql_integration.md` (the two-layer
architecture and the `.graphql`-file convention). If this skill and the docs
disagree, the docs win — tell the user so they can refile an update here.

**Before writing any tool: the proposal process is required.** New tools go through an
[MCP Tool Proposal issue](https://gitlab.com/gitlab-org/gitlab/-/issues/new?description_template=MCP%20Tool%20Proposal)
reviewed by the interim `mcp-tool-review-board`. Confirm the proposal exists (or is
waived) before building — tool proliferation degrades every agent's context, so the
bar for a new tool is deliberately high.

## What you're building

A GraphQL MCP tool is **two classes + one registration line**, executed in-process:

```
MCP client (JSON-RPC POST /api/v4/mcp, "tools/call")
  → API::Mcp::Base            (auth: PAT/token with `mcp` scope)
  → Handlers::CallTool        (looks up tool, sets current_user)
  → Manager.get_tool(name:)   (registry lookup)
  → <Name>Service             (picks version, defines agent-facing schema)
      → execute_graphql_tool(arguments)
      → <Name>Tool            (holds the operation + variable mapping)
          → GitlabSchema.execute(query, variables:, context:)   ← the actual call
          → process_result    (shape output → MCP Response)
```

- **`<Name>Tool`** (`.../<area>/<name>_tool.rb`) — subclass of `Mcp::Tools::Base::GraphqlTool`;
  loads the operation from a `.graphql` file, maps `params → variables`, optionally
  reshapes output.
- **`<Name>Service`** (`.../<area>/<name>_service.rb`) — subclass of
  `Base::GraphqlService`; the agent-facing wrapper defining `input_schema`,
  `description`, and `annotations`.
- **Registration** — one line in `manager.rb` `GRAPHQL_TOOLS`:
  `'<tool_name>' => ::Mcp::Tools::<Area>::<Name>Service`. For an EE-only tool use
  `EE_GRAPHQL_TOOLS` in `ee/app/services/ee/mcp/tools/manager.rb` instead (see
  [EE tools](#ee-tools)).

Every tool must also declare exactly one **toolset** (`toolset: :symbol` in the Service's
`register_version` metadata) from `Mcp::Tools::Toolsets::ALL` — a coverage spec fails
CI if it's missing or invalid.

Key fact: `GraphqlTool#execute` calls **`GitlabSchema.execute(...)`** — the same schema
the HTTP `/api/graphql` endpoint uses, run **as `current_user`**, so the tool inherits
the caller's permissions (don't re-check perms). Field-by-field detail of both classes,
the naming convention, the mapping cheat-sheet, and the mutation (write) deltas are in
**[references/tool-anatomy.md](references/tool-anatomy.md)**.

## GraphQL operations live in `.graphql` files — not inline strings

Every operation is a committed file under `app/graphql/queries/mcp/<domain>/`, loaded
by `GraphqlTool.load_graphql(<relative path>)`. This is enforced, not stylistic:

- The `Mcp/UseGraphqlQueryFile` RuboCop rule **fails** on an inline string / HEREDOC
  passed as `graphql_operation:` and points you at `load_graphql`.
- Files here are validated against `GitlabSchema` at build time by
  `spec/graphql/all_queries_spec.rb`, so an operation that drifts from the schema fails
  CI. An inline operation skips that safety check.

Rules for the file:
- **Name it `<name>.query.graphql` or `<name>.mutation.graphql`** in a subdirectory
  mirroring the tool's domain (`merge_requests/`, `work_items/`, `labels/`).
- **First line must be `# @feature_category: mcp_server`** — the
  `graphql_require_feature_category` lint rule fails without it.
- **Verb-first operation name** to match `app/graphql/queries` (`getMergeRequestNotes`,
  `createNote` — not `MergeRequestNotes`).
- **Load with the direct `load_graphql(...)` form, not a lambda.** `-> { load_graphql(...) }`
  rereads the file every request. The one exception is an operation *built in Ruby* by a
  class that EE prepends (`WorkItemsQueryBuilder`) — build it in a method and reference it
  with a lambda (`graphql_operation: -> { build_query }`).
- **EE-only fields go in a fragment, not a copy of the query.** Spread a fragment imported
  with `#import "./<name>.fragment.graphql"` and add a file with the same name under
  `ee/app/graphql/queries/mcp/`; `load_graphql` reads it in place of the CE one (see
  `merge_requests/get_merge_request.query.graphql`).

## Tool naming and consolidation conventions (!245400)

> **Note:** Some existing tools predate these conventions. Copy them for the **implementation pattern** but name and
> structure your new tool per the conventions below.

Every tool name uses a `verb_object` shape. The verb signals the operation class:

- **`get_`** — single object (e.g. `get_merge_request`)
- **`list_`** — collection (e.g. `list_merge_requests`)
- **`save_`** — create **or** update field mutations; presence of `id` determines which.
  Mark create-required params as `required` in the schema.
  Intentional exception: when a lifecycle action has its own mutation (e.g. `retry`, `cancel`)
  and targets the resource this tool creates, fold it behind an `action` param rather than
  adding a tool. Route on the resource's own ID, not the parent's, and state the rule in the
  tool description (`save_pipeline`: no `pipeline_id` creates, `pipeline_id` + `action`
  transitions). Annotations are per tool, so the whole tool inherits the most destructive
  action's `destructiveHint`; note the fold in the proposal.
- **`delete_`** — delete operations only; never fold into `save_`.
- **`add_`** or other verbs — reserved for objects without a typical CRUD shape (e.g. `add_commit`).

**Facets fold into `get_`, not separate tools.** Sub-reads scoped to one parent object
(notes, diffs, commits, pipelines) become an `include:` enum on the parent's `get_` tool
(e.g. `get_merge_request` with `include: diffs|commits|notes|pipelines|conflicts`), not
separate `list_*` tools. Independent collections that can be queried on their own get
their own `list_` tool (e.g. `list_merge_requests`, `list_pipelines`).

**Resource identification** is always `url` OR `project_id` + resource internal ID —
never folded into a single `id`. `url` is the single-value convenience path; `project_id`
+ `iid`/`sha`/etc. is the explicit path. When both are supplied they are cross-validated.

**Pagination** mirrors the endpoint, not a forced convention:
- GraphQL-backed tools → native cursor pagination (`first`, `after`); return `pageInfo`
  with `endCursor` and `hasNextPage`. Never hardcode the page size numbers: splat
  `Mcp::Tools::Concerns::CursorPagination.input_schema_params(items:)` into the service's
  `input_schema`, include the concern in the tool, and splat `**resolve_pagination_direction`
  into `build_variables` instead of reading `params[:first]`/`params[:after]` directly. This
  resolves conflicts when GPT clients send both `first` and `last` simultaneously.
- REST-backed tools → offset pagination (`page`, `per_page`); return `metadata` with
  `page`, `per_page`, `has_more`.

**Document intentional exceptions** in the tool proposal when a tool deliberately breaks
a convention (non-standard verb, second write tool on one resource).

## Recipe — build a new GraphQL MCP tool

0. **Confirm a tool proposal exists** (MCP Tool Proposal issue / review board — see top), and
   **build exactly what it specifies — under-ship, don't over-ship.** Adding a parameter later is
   additive and safe. Removing one is a breaking change for every caller, and registering a new
   version does not avoid the break (see Gotchas). So a param you're unsure about is far cheaper
   to add later than to remove. If the issue is project-scoped, ship
   project-scoped; capability it doesn't ask for is a separate proposal, not a bonus. Resist
   "compatibility" surface too — if this tool replaces/aliases another that still runs (see
   Renaming, tool-anatomy.md), the old tool is the compatibility path and this one need not
   absorb its parameter shape.
1. **Verify the GraphQL field exists — before writing anything.** Check that the schema
   already exposes a field covering your use case:
   - **Type file:** `app/graphql/types/<resource>_type.rb` (or `project_type.rb` /
     `group_type.rb`) — scan for the field name.
   - **Resolver:** `app/graphql/resolvers/<resource>_resolver.rb` — scan `argument`
     lines to confirm the filter args you need exist.
   - **Console fallback:** `GitlabSchema.query_type.fields.keys.grep(/keyword/)` or
     `Types::MergeRequestType.fields.keys` to list available fields at runtime. See
     **[references/graphql-api-model.md](references/graphql-api-model.md)** for more.
   - **⚠️ If the field doesn't exist: stop and alert the user.** A missing field means
     the tool isn't buildable without a schema addition — a separate MR requiring its
     own GraphQL review. Do not invent or guess field names.
   - **Check granular token directives.** Every type and mutation the operation reaches needs
     an `authorize_granular_token` directive. Without one, fine-grained tokens get null data from
     a query and an error from a mutation. **⚠️ If a type the operation reaches is listed in
     `config/authz/graphql/authorization_todo.txt`, stop and alert the user.** Adding the directive
     is a separate MR that follows
     [`graphql_implementation_guide.md`](../../../doc/development/permissions/granular_access/graphql_implementation_guide.md)
     and needs an authorization review, because it changes what every fine-grained token can reach.
     If the service does work outside GraphQL (calls a Rails service directly), check the token
     first with `authorize_granular_token!` from `Mcp::Tools::Concerns::GranularTokenAuthorization`
     (see `SavePipelineService`).
2. **Copy the closest existing GraphQL tool** — tool + service + `.graphql` + specs. A
   full read example is in **[references/worked-example.md](references/worked-example.md)**.
3. **Write the operation** in GraphiQL/console until it returns what you want (variables
   for all inputs; paginate connections), then save it as a `.graphql` file per the
   rules above. **Never inline it.**
4. **Tool class:** `graphql_operation: load_graphql('<domain>/<file>.graphql')`; omit
   `operation_name` — it's inferred from the single root field in the response. Set it
   only when the query can return several root fields at once (project-or-group
   `@skip`/`@include` tools need nothing — see `references/tool-anatomy.md`); map
   `params → variables` in `build_variables`; reshape in `process_result` if needed.
5. **Service class** (`< Base::GraphqlService`): write `toolset: :symbol` (one of
   `Mcp::Tools::Toolsets::ALL`), `input_schema` (agent-facing args + `required`;
   do **not** add `additionalProperties`), `description` (for the LLM), `human_description`
   (one sentence of at most `Ai::Catalog::ToolDescription::MAX_LENGTH` characters, shown as
   the AI Catalog tooltip; `human_description_coverage_spec.rb` fails without it on a listed
   tool), `annotations` (every tool
   declares `title`, `readOnlyHint`, `idempotentHint`, and `openWorldHint`;
   `annotation_coverage_spec.rb` fails without any of them. `title` is sentence case;
   `readOnlyHint` is `true` for reads and `false` for writes and drives pre-approval;
   `idempotentHint` is `true` for reads, and for writes only when a repeated call has
   no extra effect; `openWorldHint` is `true` when one call can start or complete a CI
   pipeline or an agent session, otherwise `false`. Write tools also declare
   `destructiveHint`; `readOnlyHint` and `destructiveHint` drive governance classification, see
   `doc/development/duo_agent_platform/mcp/_index.md#tool-governance-classification`);
   point `graphql_tool_class` at the Tool.
   Example `register_version` metadata:

   ```ruby
   register_version VERSIONS[:v0_1_0], {
     toolset: :work_items,
     human_description: 'Example description for people.',
     description: 'Example description',
     annotations: { title: 'Example title', readOnlyHint: true, idempotentHint: true, openWorldHint: false },
     input_schema: { type: 'object', properties: {} }
   }
   ```
6. **Declare the governance container.** Every tool inherits
   `{ project: :project_id, group: :group_id, project_or_group: :url }` from
   `GovernanceContainerResolver`. If these defaults cover all container arguments in your
   `input_schema`, keep them. Otherwise call the `container_arguments` macro on the service
   class with `:project`, `:group`, or `:project_or_group` (one argument that may name either).
   The macro replaces matching kinds while preserving the other defaults. For example,
   `ListVulnerabilitiesService` uses `container_arguments project: :project_full_path`, and
   `Labels::SearchService` uses `container_arguments project_or_group: :full_path`.
   When an argument is the only way to reach the container, such as a vulnerability ID or
   `save_pipeline`'s `pipeline_id`, declare a `record:` lookup lambda that returns its owning
   project or group (or a namespace). An IID, or an ID the tool looks up inside a project it
   already declares (`get_pipeline`'s `pipeline_id`), goes in `not_a_container` instead. The
   lambda only sees the value, so an IID lookup would resolve an unrelated project.
   `GetVulnerabilityService` declares:

   ```ruby
   container_arguments record: { vulnerability_id: ->(id) { ::Vulnerability.find_by_id(id)&.project } }
   ```

   The lambda form fits an argument that holds one record ID. For a list-valued argument,
   follow `LinkWorkItemsService`: it declares `container_arguments record: :work_items_ids`
   and overrides `governed_containers` to resolve every ID with `also_governed_by_all`. Its
   `global_work_item_id?` filter drops every ID that isn't a work item Global ID, so replace the
   filter and the `work_item_containers` lookup to match your record type.
   If no argument identifies a container, directly or through a record, mark the class
   `ungovernable!` instead (see `GetServerVersionService`).
   `ee/spec/lib/ai/tool_rules/governable_tools_container_spec.rb` checks for a usable
   declaration and recognized kinds, and that every input property is classified. Add each
   property that never names a project or group to the tool's entry in that spec's
   `not_a_container` list. Overriding `:project_or_group` replaces the `url` default, so a tool
   that also takes `url` declares both, for example `project_or_group: %i[full_path url]`.
   List only properties the tool accepts and doesn't declare, or the spec flags the entry as
   stale. Full contract:
   [`_index.md#declare-the-namespace-that-governs-the-tool`](../../../doc/development/duo_agent_platform/mcp/_index.md#declare-the-namespace-that-governs-the-tool).
7. **Agent-as-consumer review** — review name/description/schema/output as the LLM sees
   them, *before* specs. See **[references/agent-consumer-review.md](references/agent-consumer-review.md)**.
8. **Register** in `manager.rb` `GRAPHQL_TOOLS` — or `EE_GRAPHQL_TOOLS` in
   `ee/app/services/ee/mcp/tools/manager.rb` for an EE-only tool (see [EE tools](#ee-tools)).
9. **Update the `list_tools` specs — required, both files.** Each holds its own copy of the
   same `expected_annotations` hash, so both need the identical
   `'<tool_name>' => { 'title' => '<title>', 'readOnlyHint' => true, 'idempotentHint' => true,
   'openWorldHint' => false }` entry (plus `'destructiveHint'` for a write) under the
   matching comment bucket (write non-destructive / write destructive / read-only) — annotations
   only, neither file asserts `description` or `inputSchema`. Include every key the tool
   declares: the spec compares the whole hash with `eq`. The toolset is not part of
   `annotations`; `tools/list` sends it as `_meta['com.gitlab/toolset']`. Both files also
   assert every service under the MCP tools tree is registered in `Mcp::Tools::Manager`, so
   they catch a skipped step 8.
   - `spec/requests/api/mcp/handlers/list_tools_spec.rb` — its annotations example is guarded
     `unless: Gitlab.ee?`.
   - `ee/spec/requests/api/mcp/handlers/list_tools_spec.rb` — unguarded, and its hash also
     lists EE-only tools.
   Only one of the two annotations examples runs in a given pipeline, so green specs never
   prove you updated both files.
   A read-only tool (`readOnlyHint: true`) must ALSO be added to the two Duo Workflow Service
   preapproved-tool lists, which are deliberately literal so pre-approval gets a review:
   `ee/spec/services/ai/duo_workflows/mcp_config_service_spec.rb` (`read_only_tool_names`) and
   `ee/spec/requests/api/ai/duo_workflows/workflows/ws_spec.rb` (`mcp_preapproved_tools`) — both
   alphabetical, one name per line. These fail only in `rspec-ee` jobs, so a green local run of
   the MCP specs never catches them.
10. **Unit specs** for the Tool and the Service. Lock the service `input_schema` as a
   whole with a single `expect(...).to eq({ … })` (a full version-lock, like
   `list_merge_requests_service_spec`), not property-by-property — it catches accidental
   schema drift across versions. Don't re-assert `readOnlyHint` here: the `list_tools`
   specs (step 9) already cover annotations, so a per-tool "is marked read-only" example
   is redundant. Match the sibling MCP specs' `feature_category: :mcp_server` on both files.
   A tool that returns more than one record also gets
   `it_behaves_like 'an MCP tool that avoids N+1 queries'` in the service spec. Copy the setup from
   `list_merge_requests_service_spec`: one record before the control call, and each added record in
   its own new subgroup and project, since authorization runs per parent and shared parents hide
   the N+1. When the extra queries come from existing GraphQL code, find or open an issue, set
   `threshold:` to the exact increase (run once at 0 to read it), and put a `# TODO: <issue URL>`
   line above it. Measure in EE and with `FOSS_ONLY=1`. If the counts match, use one ungated CE
   example; if they differ, gate the CE example with `context 'when CE edition', unless: Gitlab.ee?`
   and put the EE example in `ee/spec/services/ee/mcp/tools/`. When both reach zero, delete the EE
   example and drop the CE gate.
   `GraphqlTool#initialize` requires `access_token:`, so build the tool with
   `described_class.new(current_user:, params:, version:, access_token: nil)` (a spec without it
   fails with `ArgumentError: missing keyword: :access_token`). `graphql_tool_spec.rb` already
   asserts the token reaches the GraphQL context, so add a per-tool example only when the tool
   overrides `execute` (as `labels/search_tool_spec.rb` does). For token coverage, add a context
   for the tool to `spec/requests/api/mcp/granular_token_authorization_spec.rb`, which also
   catches a missing directive.
11. **Update user docs:** `doc/user/model_context_protocol/mcp_server_tools.md`.
12. **`bundle exec rubocop` + `bundle exec rspec`** the changed files; fix failures. Also
    run `bundle exec rspec spec/graphql/all_queries_spec.rb` — it validates your new
    `.graphql` file against `GitlabSchema`, so a bad field/arg fails here. **It does not check
    `id` selections** — a missing `id` passes rspec and only fails ESLint in CI
    (`eslint-changed-files` on tier 1, `eslint` from tier 2), where
    `@graphql-eslint/require-selections` runs. To run it locally, run `./scripts/dump_graphql_schema`,
    then `yarn run lint:eslint <file>`. The script works without Docker, and it clears the ESLint
    cache, so a stale schema error does not come back.
    Green specs are not proof the query lints.

## Gotchas (learned the hard way)

- **Don't register a new version to change a tool.** Clients that don't pin a version get the
  newest one, so a new version still breaks them. Make the change additive or treat it as
  breaking, per `_index.md#modifying-an-existing-tool`.
- **Declare every argument that identifies a container.** The default `container_arguments`
  covers `project_id`, `group_id`, and `url`. Other names, such as `project_full_path`, and
  indirect identifiers, such as `vulnerability_id`, need explicit declarations so governance
  can resolve their containers (step 6 above). Otherwise calls that name the container that
  way are served ungoverned, and no tool rule applies.
- **Inline operation → RuboCop failure.** `Mcp/UseGraphqlQueryFile` rejects a
  string/HEREDOC as `graphql_operation:`; use a `.graphql` file via `load_graphql`.
- **Missing `# @feature_category:` → lint failure.** Every `.graphql` file needs it as
  the first line (`graphql_require_feature_category`).
- **`load_graphql` in a lambda rereads the file per request.** Use the direct form, EE
  fragments included; a method + lambda is only for an operation built in Ruby.
- **Don't hand-set `additionalProperties`.** `SchemaDefaults` applies `false`
  automatically (!243352); setting it manually is redundant and will be flagged.
- **`readOnlyHint` changes behavior, not just docs.** The pre-approved tool list is
  derived from it (!231431); a write wrongly marked `readOnlyHint: true` runs without
  confirmation. Every tool must declare it (GET routes get no automatic `readOnlyHint`),
  and `annotation_coverage_spec.rb` fails without it. The spec also requires `title`,
  `idempotentHint`, and `openWorldHint` on every tool; those are informational for MCP
  clients and do not change behavior. Governance also reads `readOnlyHint` and
  `destructiveHint`; see
  `doc/development/duo_agent_platform/mcp/_index.md#tool-governance-classification`.
- **If you set `operation_name`, it's the root field, not the `query Name` label.**
  `{ project(...) { … } }` → `'project'`. Leave it unset and inference uses the single
  key in `data`; it raises if the response has more than one root field.
- **Unused declared variable → validation error.** Don't declare `$x` you don't reference.
- **Undeclared argument → validation error.** Only pass args the field defines (verify
  with `.arguments.keys`).
- **`iid` is a `String` in GitLab GraphQL**, not Int — `iid: "1"`.
- **Client-side post-filtering breaks pagination** — prefer a real server-side arg; if
  none exists, consider cutting the input from v1 (see references/graphql-api-model.md).
- **`position` (DiffPositionType) is null** for non-diff notes — expected.
- **Select `id` on every object type that has one — it is lint-mandated, not padding.**
  `@graphql-eslint/require-selections` (error, applies to `**/*.graphql`) requires `id` on
  `project`, `group`, connection `nodes`, `author`, etc. **`spec/graphql/all_queries_spec.rb`
  passes without them** — it only checks schema-correctness — so the *only* thing that catches a
  missing `id` is ESLint in CI (step 12 has the jobs and the local command; `graphql-verify`
  runs only the `gitlab:graphql:*` rake tasks). Never remove an `id` to "slim" a payload; a
  reviewer (human or agent) suggesting that is wrong.
- **Unwrap GIDs to numeric IDs in `process_result` — but only for global-ID-addressed
  resources (groups, projects, pipelines).** A raw `gid://gitlab/Group/123` in the output cannot
  be fed back into `group_id`/`project_id` inputs, so agents chaining calls hit not-found errors.
  Unwrap with `GlobalID.parse(node['id']).model_id.to_i` (pattern: `get_project_tool`,
  `list_groups_tool`, `list_projects_tool`). Do **NOT** unwrap ids of iid-addressed resources
  (work items, merge requests, issues): `model_id` is the global database key, not the iid, and
  an agent feeding it back as `*_iid` silently operates on the wrong record — expose `iid`
  alongside the GID instead. (Convention decided in
  https://gitlab.com/gitlab-org/gitlab/-/work_items/628289.)
- **A root `oneOf`/`anyOf` silently disables `additionalProperties: false`.** `SchemaDefaults`
  skips composition schemas (tool-anatomy.md), so expressing the choice between `url` and the
  `project_id` + internal-ID group as a schema `oneOf` quietly stops unknown args being
  rejected. Enforce the identifier rule in Ruby instead (in `resolve_*`), and keep the schema
  composition-free so the strictness guard survives. The rule itself: a caller provides either
  `url` or the ID group, and when both are supplied they are cross-validated — a mismatch raises
  an error. State the rule once in the tool `description`, not in each property.
- **`find_project!` / `find_group!` fold authorization in — "forbidden" and "missing" are indistinguishable.**
  `ResourceFinder#find_project!` and `#find_group!` check `Ability.allowed?` after the DB lookup.
  If the record is missing **or** the caller lacks the required ability, both raise the same
  `"'<id>' not found or inaccessible"` `StandardError`. This is intentional: a distinct
  `"Access denied"` message would let an authenticated caller enumerate private projects/groups
  by comparing error strings. Do **not** add a separate authorization check after calling these
  finders — the check is already inside them. If you need a non-default ability (e.g.
  `:read_merge_request` instead of `:read_project`), pass it as `ability:`:
  `find_project!(project_id, ability: :read_merge_request)`. The same uniform-error guarantee
  applies regardless of which ability you pass.
- **Describe a project/group argument as taking the plain full path, not a URL-encoded path.**
  Use "ID or full path, e.g. `gitlab-org/gitlab`". The encoded form (`gitlab-org%2Fgitlab`)
  also works, because `ResourceFinder` and `ApiTool` percent-decode the path at the MCP
  boundary, but that decode exists only so descriptions copied from REST routes stay correct.
  Use the plain form in examples and `input_schema` descriptions. This keeps recurring because
  the REST API docs correctly say "URL-encoded path" (Rack decodes it there); that wording
  doesn't transfer to MCP.
- **Don't hardcode a value list the schema already derives from a model.** GraphQL
  `enum`s are often generated from a model constant (e.g. `DuoWorkflowStatusGroup` is built
  from `Ai::DuoWorkflows::Workflow::GROUPED_STATUSES`). Derive your `input_schema` `enum`
  from that same constant so they stay in lock-step; a hand-copied list silently drifts and
  starts rejecting values the schema accepts. Point at the source of truth, don't duplicate
  it (same for a URL you could read off the model instead of re-templating the route).
- **When you alias/replace another tool, read its real source, not the catalog blurb.** Catalog
  and doc descriptions drift (a tool documented as "project or group" was project-only in code).
  Open the actual tool definition to learn its true parameters and scope. And a `tool_aliases`
  entry only helps clients that had the *old name advertised by the MCP server* — if the tool
  you're replacing lives elsewhere (e.g. a Duo Workflow Python tool that was never MCP-served),
  no MCP client cached the old name, and if it still runs it remains the compatibility path.
  Don't claim the alias "protects cached clients" without confirming the old name was ours.
- **Where you declare an alias depends on the tool type.** Custom, GraphQL, and aggregated tools
  override `self.tool_aliases` on the class. API tools (`route_setting :mcp`) set `tool_aliases:` in
  the route settings instead — the class override does nothing for them, since one `ApiTool` class
  backs every route. `tool_aliases:` on a route that also sets `aggregators:` is ignored; alias that
  tool through the aggregator class's `self.tool_aliases`.
- **An MCP tool that does the same thing as a Duo Agent Platform tool needs `tool_aliases`.**
  Alias the governed Duo Agent Platform tool's name (declared as above) so the new tool shares
  its rule instead of adding a row an admin must configure separately. A rule on a retired
  MCP-only tool can't be edited or removed afterward, and an alias doesn't carry it over. See
  `doc/development/duo_agent_platform/mcp/_index.md#renaming-a-tool`.
- **Dynamically dispatched `perform_v*` methods require a `keela_excluded.yml` entry.**
  `Versionable` dispatches `perform_v<X>_<Y>_<Z>` dynamically and falls back to the latest
  registered version without a `perform_default` override. When a service omits `perform_default`,
  add its `perform_v*` method to `scripts/lint/keela_excluded.yml` so unused-method linting does not
  flag it.
- **An aggregator that overrides `perform_default` without `super` must call `record_dispatch`.**
  The base `AggregatedService#perform_default` attaches the dispatched sub-tool name to the response
  for `mcp.log` and the finish event. Skip it and that telemetry is lost. An aggregator that calls
  `super` and then builds a new response must copy the `DISPATCH_KEY` entry onto it, as
  `StartDuoSessionService` does.
  `spec/services/mcp/tools/base/aggregated_service_descendants_spec.rb` enforces this for every
  aggregator, so add dispatch arguments for a new one there.
- **Add the tool to the built-in catalog only if a custom agent would use it.** Registering in
  `manager.rb` already exposes the tool to **agentic chat** (`Ai::DuoWorkflows::McpConfigService`
  injects the GitLab MCP server's tools). The extra entry in
  `ee/lib/ai/catalog/built_in_tool_definitions.rb` — plus an `Ai::ToolRules::Registry`
  privilege-group mapping, or it's silently ungovernable — is what lets a **custom AI Catalog
  agent** select the tool. So ask: *would someone building a custom agent want to grant this
  tool?* Yes → add it; no → don't. Omitting is safe (adding an entry later is additive), whereas
  removing one is a **breaking change**: custom agent definitions store the tool's catalog `id`
  (`BuiltInTool.where(id: tool_ids)`), so removal makes those stored references silently dangle —
  the same expand-safe / contract-breaking asymmetry as an `input_schema` param. When unsure,
  omit and revisit; it's ultimately a proposal / review-board call.

## EE tools

- **EE-only tool** — follow [EE-only features](../../../doc/development/ee_features.md#ee-only-features):
  the Tool and Service go under `ee/app/services/mcp/tools/<area>/` (for example
  `Mcp::Tools::Security::ListVulnerabilitiesService`). Put the operation under
  `ee/app/graphql/queries/mcp/<area>/`.
  `EE::Mcp::Tools::Base::GraphqlTool.read_graphql_file` checks the EE root first, so
  `load_graphql('<area>/<file>.graphql')` works unchanged. Register it in `EE_GRAPHQL_TOOLS` (or
  `EE_CUSTOM_TOOLS`) in `ee/app/services/ee/mcp/tools/manager.rb` — registering an EE service in
  the CE `GRAPHQL_TOOLS` raises `NameError` in FOSS. Specs go under `ee/spec/`, and the
  `expected_annotations` entry goes only in `ee/spec/requests/api/mcp/handlers/list_tools_spec.rb`.
- **EE behavior on a CE tool** — follow
  [Extend CE features with EE backend code](../../../doc/development/ee_features.md#extend-ce-features-with-ee-backend-code);
  the module goes in `ee/app/services/ee/mcp/tools/<area>/<name>_{service,tool}.rb`. For example,
  `EE::Mcp::Tools::WorkItems::ListWorkItemsService#input_schema` adds the EE-only filters with
  `deep_merge`. For EE-only GraphQL fields, see
  [Add fields that exist only in EE](../../../doc/development/duo_agent_platform/mcp/graphql_integration.md#add-fields-that-exist-only-in-ee).

## Testing locally (easy loop)

**Prove it with a real `tools/list` + `tools/call` round trip, not just specs.** A spec run
confirms the classes wire up; it does not confirm the tool is advertised or that a call returns
what you promised. Restart the app first (`gdk restart rails-web`) so the new tool registers —
`Manager` memoizes `GRAPHQL_TOOLS`.

- **Request spec** (canonical): pattern in `spec/requests/api/mcp/handlers/call_tool_spec.rb`.
- **In specs, authenticate the way clients do: an OAuth token with the `mcp` scope.** MCP
  clients register through dynamic client registration and send `Authorization: Bearer`, so
  use `create(:oauth_access_token, user: user, scopes: [:mcp])`. A personal access token is
  the wrong shape either way. The factory default `[:api]` is refused outright, since
  `lib/api/mcp/base.rb` requires the `mcp` or `granular` scope. And `scopes: [:mcp]` passes
  model validation but is missing from `Gitlab::Auth.available_scopes_for`, so no user can
  create one through the UI or the self-serve token API.
- **Don't hardcode the GDK URL, and don't assume port 3000.** Puma may bind a UNIX socket
  (`config/puma.rb`), so `127.0.0.1:3000` can be refused; the app is reachable through nginx at
  whatever `Gitlab.config.gitlab.url` reports (e.g. `https://gdk.test:3443`). Derive it.
- **A `rails runner` script is the most reliable driver.** `curl` to `gdk.test` may hit a
  permission prompt, and a runner script also gives you DB access to pick fixtures inline. Real
  HTTP, self-signed cert, URL derived:
  ```ruby
  require 'net/http'; require 'json'
  base  = URI("#{Gitlab.config.gitlab.url}/api/v4/mcp")
  # A console can mint an mcp-scope PAT even though the UI cannot offer one. Fine for
  # smoke-testing a tool; specs still want the OAuth token above.
  token = User.find_by_username('root').personal_access_tokens.create!(
    name: 'mcp-verify', scopes: [:mcp], expires_at: 7.days.from_now)
  token.set_token('someknownvalue'); token.save! # token.revoke! when done
  def rpc(base, tok, body)
    req = Net::HTTP::Post.new(base)
    req['Authorization'] = "Bearer #{tok}"; req['Content-Type'] = 'application/json'
    req.body = body.merge(jsonrpc: '2.0', id: 1).to_json
    opts = { use_ssl: base.scheme == 'https', verify_mode: OpenSSL::SSL::VERIFY_NONE }
    JSON.parse(Net::HTTP.start(base.hostname, base.port, **opts) { |h| h.request(req) }.body)
  end
  # rpc(base, 'someknownvalue', { method: 'tools/list' })
  # rpc(base, 'someknownvalue', { method: 'tools/call', params: { name: '<tool>', arguments: {...} } })
  ```
  Check `tools/list` for registration + the schema the model actually sees; check `tools/call`
  for the result shape, and confirm removed/invalid args are rejected. Measuring the advertised
  JSON (`{name, description, inputSchema}.to_json.length`) against the other tools' is a cheap way
  to catch a bloated schema — `tools/list` is paid once per session for every tool.
- **`curl`** works too if unblocked: `POST {url}/api/v4/mcp -k -H "Authorization: Bearer <PAT>"`
  with the same JSON-RPC body.
- **MCP Inspector:** `npx @modelcontextprotocol/inspector` → Streamable HTTP → the
  endpoint + bearer header.
-  **Claude Code:** `claude mcp add --transport http gitlab-gdk <url> --header "Authorization: Bearer <PAT>"`.
- **Console:** introspect the GraphQL query directly with `GitlabSchema.execute(...)`.

## References

| Topic | Location |
|---|---|
| Two-class field-by-field detail, naming, mapping, mutation deltas | [references/tool-anatomy.md](references/tool-anatomy.md) |
| How the GraphQL API is built + how to discover it (introspection) | [references/graphql-api-model.md](references/graphql-api-model.md) |
| Full worked read example (`get_commit`) | [references/worked-example.md](references/worked-example.md) |
| Agent-as-consumer review checklist | [references/agent-consumer-review.md](references/agent-consumer-review.md) |
| Canonical dev docs | `doc/development/duo_agent_platform/mcp/{_index,graphql_integration}.md` |
| Framework classes | `app/services/mcp/tools/base/graphql_tool.rb`, `.../base/graphql_service.rb`, `.../manager.rb` |
| Concerns | `app/services/mcp/tools/concerns/{resource_finder,url_parser,content_validation,constants}.rb` |
| Closest read / write templates | `.../commits/get_commit_{tool,service}.rb` / `.../notes/save_note_{tool,service}.rb` |
| Project-or-group tool template | `.../labels/search_{tool,service}.rb` + `app/graphql/queries/mcp/labels/search.v0_1_0.query.graphql` |
| RuboCop rule forbidding inline operations | `rubocop/cop/mcp/use_graphql_query_file.rb` |
