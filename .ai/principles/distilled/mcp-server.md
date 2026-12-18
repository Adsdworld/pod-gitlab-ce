---
source_checksum: 7887d9cce99525e4
distilled_at_sha: aaf3967a4fe590e54615cf25852b208757c3a290
---
<!-- Auto-generated from docs.gitlab.com by gitlab-ai-principles-distiller — do not edit manually -->

# MCP Server Principles

## Checklist

### Tool Proposal and Governance

- Submit a [MCP Tool Proposal issue](https://gitlab.com/gitlab-org/gitlab/-/work_items/new?related_item_id=undefined&type=ISSUE&description_template=MCP%20Tool%20Proposal) and follow the template before implementing any new tool; the `mcp-tool-review-board` committee evaluates proposals before implementation.
- Implement tools that interact with GitLab resources in the MCP Server (or Agent Platform for short-term needs); implement tools that do not interact with GitLab resources in the Agent Platform.
- DO NOT add a new tool when an existing tool can handle the capability with parameter adjustments; prefer consolidation via an enum or parameter over proliferation.
- Declare container arguments on custom, GraphQL, and aggregated service classes with `container_arguments`, including lookups under `record:` for arguments that identify an owning container indirectly; use `ungovernable!` only when no argument identifies a project or group.
- For a route-backed tool with no project or group identifier, set `ungovernable: true` on `route_setting :mcp` instead of using the class macro.
- For route-backed `ApiTool` tools, `:project` and `:group` authorization boundary types resolve the route's `:id`; with no boundary type, use the default declaration. Declare extra container arguments with route-level `container_arguments:`, using `record:` lookups for record or namespace arguments; the declaration merges with the boundary-derived kind. Pass EE-only declarations through a CE helper overridden in EE.
- Use the default `{ project: :project_id, group: :group_id, project_or_group: :url }` container declaration when those argument names fit the input schema; customize differing names with `container_arguments`, which replaces matching kinds while preserving other defaults.
- Use `:project_or_group` as the container kind when a single argument may name either a project or a group.
- Govern URL arguments by every project or group resolved by the supported URL parsers, so the most restrictive tool rule applies. Resolve every identifier in list arguments rather than only the first; skip identifiers that resolve to no project or group.
- When an argument names a record rather than a project or group directly, declare it under the `record:` kind with a lookup lambda (e.g., `container_arguments record: { vulnerability_id: ->(id) { ::Vulnerability.find_by_id(id)&.project } }`); the lookup may return a project, group, or namespace (a project namespace becomes its project; a personal namespace is not counted). A lookup returning `nil` adds no container, so the call is not governed by that argument and the tool returns its own error.
- DO NOT add a separate authorization check after calling `ResourceFinder#find_project!` or `#find_group!`; both finders fold authorization into the DB lookup and raise `"'<id>' not found or inaccessible"` on failure to prevent resource enumeration. Pass a non-default ability with the `ability:` keyword.
- Ensure `ee/spec/lib/ai/tool_rules/governable_tools_container_spec.rb` passes: every governed tool must declare a container argument or be marked `ungovernable!`, the declared argument must exist in the tool's input schema, the declaration must use a recognized container kind (`:project`, `:group`, `:project_or_group`, or `record:`), and every input property must be either declared or listed for that tool as never naming a project or group.
- DO NOT add an MCP tool to `Ai::ToolRules::Registry::UNGOVERNED_TOOLS`, which holds only GitLab Duo Agent Platform tools; a tool listed there gets no row on the **Tool management** tab, so an administrator cannot set any rule on it, including **Always Deny**.
- Implement `governed_containers` on every `GraphqlTool`, returning the projects or groups it acts on from the same lookups `build_variables` uses (it raises `NotImplementedError` by default); for custom or aggregated services, override `governed_containers(arguments)` and wrap the project lookup in `tool_governed_containers`. Still declare `container_arguments` on these classes, because telemetry and the guardrail spec read that declaration.

### Tool Naming and Consolidation

- Use `verb_object` shape for all tool names: `get_` for a single object, `list_` for a collection, `save_` for create/update mutations, `delete_` for delete operations, and `add_` (or another deviation) for objects without a typical CRUD shape (e.g., commits, branches, sessions).
- DO NOT fold `delete_` operations into `save_` tools; keep them separate for governance handling.
- Use a `save_` tool's `action` parameter to fold non-field-mutation lifecycle actions (e.g., `retry`, `cancel`) on the same resource when they don't warrant a dedicated tool; route on the presence of the resource's own ID rather than the parent identifier, and document this as an intentional exception.
- Keep `project_id` and the resource's internal ID (e.g., `merge_request_iid`, `work_item_iid`, `commit_sha`) as separate parameters; DO NOT fold them into a single `id`.
- Accept either `url` (a full GitLab URL) or the ID group (`project_id` plus the resource's internal ID) as input; include `Mcp::Tools::Concerns::UrlParser` and `Mcp::Tools::Concerns::ResourceFinder` to resolve them. When both are supplied, cross-validate and raise an error on mismatch.
- Use plain project and group full paths in examples and `input_schema` descriptions. Accept encoded paths only through boundary decoding in `ResourceFinder` or `ApiTool`; tools passing paths directly to GraphQL require plain paths. DO NOT decode paths in `Gitlab::ResourceLookup`, which would allow double-encoded REST paths.
- Merge scoped search variants into the unified `search` tool with a `scope` parameter instead of adding per-resource search tools.
- Document intentional exceptions (one-off action verbs, a second write tool on one resource) in the tool proposal so they are not mistaken for oversights.
- DO NOT rename or remove `tool_name` keys registered in `Mcp::Tools::Manager`; they are a public, append-only contract, and renaming a Ruby class does not rename its registered tool.
- Rely on `Base::BaseService` treating an explicit `null` or `""` for an optional parameter the same as an omitted key; DO NOT add custom handling for it.
- DO NOT state a default in a tool description, a parameter description, or a `default` key in the input schema; GPT-based clients copy stated defaults into every call. Describe the behavior when the parameter is omitted instead (e.g., "Returns open issues unless `state` is set"); enforced by `spec/services/mcp/tools/schema_defaults_spec.rb`.

### Tool Reads, Facets, and Pagination

- Fold facets scoped to one parent object into that object's `get_` tool via an `include` parameter (e.g., `get_merge_request` with `include: ["diffs"]`); declare `include` as an array of enum values bounded with `maxItems` even when only one facet per call is supported.
- Give independent collections their own `list_` tool (e.g., `list_merge_requests`, `list_pipelines`).
- Scope facet pagination to the `get_` reader; name parameters `<facet>_first`/`<facet>_after` (and `<facet>_last`/`<facet>_before` when reading from the end matters); build them with `Mcp::Tools::Concerns::CursorPagination.input_schema_params`; return the connection's `pageInfo` alongside the nodes.
- Add a `detail` enum (`none`/`stats`/`full_patch`) on diff-bearing reads where the diff dominates the payload; DO NOT retrofit `detail` where a better-suited knob already exists (file content uses line pagination `offset`/`limit`; job logs use byte pagination `byte_offset`/`byte_limit`).
- Prefer a filter parameter over a new facet or tool when one facet is a subset of another (e.g., `job_status: failed` instead of a separate `failing_jobs` facet).
- Mirror the pagination scheme of the endpoint the tool wraps; DO NOT translate between schemes (e.g., do not wrap offset pagination in an opaque cursor).
- Use offset pagination (`page`, `per_page` defaulting to 20 capped at 100, returning `metadata` with `page`, `per_page`, `has_more`) for REST-backed tools.
- Use native cursor pagination (`first` defaulting to 20 capped at 100, `after`, returning `pageInfo` with `endCursor` and `hasNextPage`) for GraphQL-backed tools.
- Return a `system_instruction` telling the caller how to fetch the next window from content readers (line or byte range pagination).
- Unwrap GIDs to numeric integers in `process_result` for resources addressed by global numeric ID (groups, projects, pipelines) using `GlobalID.parse(node['id']).model_id.to_i`; DO NOT unwrap IDs of iid-addressed resources (work items, merge requests, issues) — expose `iid` alongside the GID instead.

### REST API Tool Implementation

- Add `route_setting :mcp, tool_name: :name, params: [...], resource_name: "resource"` to an API route to expose it as an MCP tool; use a lowercase `resource_name` string for resource-specific 404 messages.
- Declare every tool argument in `route_setting :mcp` under `params:`. Calls with undeclared arguments fail validation.
- Use the declared arguments as route input. Do not read the MCP request body or depend on query-string values other than the authentication token and `sudo`.
- Add the matching `allow_mcp_access_*` call (`allow_mcp_access_read`, `allow_mcp_access_create`, `allow_mcp_access_update`, `allow_mcp_access_delete`) to the API class for each HTTP method used by its MCP routes; include `::API::Concerns::McpAccess` in the class.
- Use `Base::AggregatedService` for aggregated REST tools that consolidate multiple related API endpoints (e.g., global, group, and project search into one tool); register underlying API tools with `aggregators: [AggregatorClass]` in their route settings.
- Record the dispatched sub-tool in aggregated tools: if the aggregator overrides `perform_default` without calling `super`, pass the response through `record_dispatch(response, tool)`; if it calls `super` and builds a new response, copy the `DISPATCH_KEY` entry onto the new response. Add dispatch arguments for a new aggregator to `spec/services/mcp/tools/base/aggregated_service_descendants_spec.rb`, which fails for any aggregator that does not record the dispatched sub-tool.

### GraphQL Tool Implementation

- Use the two-layer architecture for GraphQL-backed MCP tools: a `GraphqlTool` subclass (Layer 1) handles GraphQL execution, and a `GraphqlService` subclass (Layer 2) handles validation, versioning, and response formatting.
- Name service and tool subclasses after the operation without a `Graphql` prefix (e.g., `Mcp::Tools::Labels::SearchService`, `Mcp::Tools::Notes::SaveNoteTool`); only the base classes `GraphqlService` and `GraphqlTool` keep the prefix.
- Store each tool's GraphQL operation in a `.graphql` file under `app/graphql/queries/mcp/` in a subdirectory mirroring the tool's domain; load it with `GraphqlTool.load_graphql` using the direct form (not a lambda) in `register_version`, because a lambda rereads the file on every request. Exception: use a lambda (`graphql_operation: -> { build_query }`) only for an operation built in Ruby by a class that EE prepends, such as `WorkItemsQueryBuilder`.
- Add EE-only fields through a fragment instead of copying the query into `ee/`: spread the fragment in the CE query, import it with `#import "./<name>.fragment.graphql"` from the same directory, give the CE fragment a field the query already selects (a fragment cannot be empty), and put the EE fields in a same-named fragment file under `ee/app/graphql/queries/mcp/`. Cover the EE fragment with a spec that runs the tool in EE, because `all_queries_spec.rb` validates only the CE fragment.
- Name `.graphql` files with a `.query.graphql` or `.mutation.graphql` suffix; use a verb-first name for queries (e.g., `getWorkItemTypes`) and mutations already use verb-first names (e.g., `createNote`).
- Start every `.graphql` file with a `# @feature_category:` comment; the `graphql_require_feature_category` lint rule fails CI without it.
- DO NOT embed GraphQL operations as inline strings or HEREDOCs; the `Mcp/UseGraphqlQueryFile` RuboCop rule flags inline strings or HEREDOCs passed as `graphql_operation:`, and `spec/graphql/all_queries_spec.rb` validates `.graphql` files against `GitlabSchema` in CI.
- When a query can return multiple root response keys, set `operation_name` in the version metadata to the desired key in `data` (use the alias if the field is aliased), not the GraphQL operation name. If `operation_name` is unset, `GraphqlTool` uses the single key in `data` and raises `GraphqlTool::MultipleRootFieldsError` during payload extraction if `data` has multiple keys. DO NOT rescue `GraphqlTool::MultipleRootFieldsError` as an argument validation error because it indicates a tool configuration error.
- Register GraphQL tools in `Mcp::Tools::Manager` under `GRAPHQL_TOOLS` with the tool name as key and the service class as value.
- Override `graphql_tool_class` in the service wrapper to return the corresponding `GraphqlTool` subclass; call `execute_graphql_tool(arguments)` in version-specific `perform_v<X>_<Y>_<Z>` methods.
- DO NOT add `additionalProperties: false` to `input_schema`; the shared tool abstraction rejects unrecognized arguments by default. Set `additionalProperties: true` only to accept arbitrary arguments. Schemas using `oneOf`, `anyOf`, `allOf`, or `$ref` keep their own behavior.
- Call the `container_arguments` macro on GraphQL service classes to declare which input argument names the project or group (see Tool Proposal and Governance).
- Add unit tests for the GraphQL tool (construct it with the `access_token:` keyword, e.g. `described_class.new(current_user:, params:, version:, access_token: nil)`), integration tests for the service, and update `ee/spec/services/ee/mcp/tools/manager_spec.rb`, `spec/requests/api/mcp/handlers/list_tools_spec.rb`, and `ee/spec/requests/api/mcp/handlers/list_tools_spec.rb`.
- Add an N+1 test with the `'an MCP tool that avoids N+1 queries'` shared example for a tool that returns more than one record; copy the setup from `spec/services/mcp/tools/merge_requests/list_merge_requests_service_spec.rb` (one record before the control call, each added record in its own new subgroup and project). If the extra queries come from existing GraphQL code, set `threshold:` to the exact increase and link an issue in a `# TODO:` comment above the `it_behaves_like` line. Measure in EE and with `FOSS_ONLY=1`; if the counts differ, gate the CE example with `context 'when CE edition', unless: Gitlab.ee?` and put the EE example under `ee/spec/services/ee/mcp/tools/`.
- Declare a key from the rate-limit registry (`SupportedRateLimits`) with `rate_limit :key` on a GraphQL service class to limit per-user calls; `GraphqlService` checks it before building the tool and returns a `rate_limited` error. Gate the limit (e.g., behind a feature flag) by overriding the private `rate_limit_enabled?` method.
- Use `Mcp::Tools::Security::RateLimited` for security tools. Its `rate_limit_enabled?` applies the limit only when `mcp_security_rate_limits` is enabled for the user. Do not apply this flag to other tools that declare `rate_limit`.

### Tool Versioning

- Register versions using a version from `Mcp::Tools::Concerns::Versionable::VERSIONS`, for example `register_version VERSIONS[:v0_1_0], { ... }` for aggregated, custom, and GraphQL tools; implement a corresponding `perform_v<X>_<Y>_<Z>` method and update `perform_default` to delegate to the latest version. API tools default to version `0.1.0`. The `Mcp/VersionedMethodNaming` RuboCop rule flags legacy names such as `perform_0_1_0` and `build_variables_0_1_0` (`rubocop -A` corrects them).
- DO NOT register a new version to change an existing tool; clients can pin an exact version through `com.gitlab/tool_requirements` in the `_meta` of `tools/call` (ranges are rejected), but clients that do not pin get the newest registered version, so a new version changes the tool for them as soon as it is deployed.
- Make additive changes to existing tools (a new optional parameter or output field); treat any other change (removing a parameter, making a parameter required, changing what an existing parameter, default, or output field does) as a breaking change, and add an opt-in parameter to change behavior without a break (see [deprecation guidelines](https://docs.gitlab.com/development/deprecation_guidelines/)).
- Define `build_variables_v<X>_<Y>_<Z>` methods for version-specific variable building; `build_variables_for_version` calls the version-specific method when it exists and falls back to `build_variables`. DO NOT give `build_variables_v*` methods parameters; `build_variables_for_version` calls them with no arguments.

### Tool Renaming and Aliases

- Override `tool_aliases` on the tool class (or use `tool_aliases:` in the route setting for API tools) to include the old name when renaming a tool; DO NOT remove aliases until a dedicated identity mechanism decouples governance from rename aliases (tracked in [work item 609451](https://gitlab.com/gitlab-org/gitlab/-/work_items/609451)).
- Update all references to the new tool name in route settings, test files, documentation, and hardcoded references when renaming.
- DO NOT use `tool_aliases:` on a route that also sets `aggregators:`; aliases for aggregated tools come from the aggregator class's `self.tool_aliases`.
- Declare the name of an existing GitLab Duo Agent Platform tool in `tool_aliases` when a new MCP tool does the same thing (e.g., `save_merge_request` declares `create_merge_request` and `update_merge_request`); otherwise the MCP tool gets its own row on the **Tool management** tab and an administrator must configure it separately.

### Tool Availability and Discovery

- Override `available?(current_user)` on custom, GraphQL, or aggregated service classes to filter `tools/list` for a user (e.g., behind a feature flag); use the `current_user` argument rather than instance state, because tool instances are shared across concurrent requests. DO NOT rely on it to block `tools/call` or hide tools from the AI Catalog picker; neither checks it. Route-backed API tools are always considered available.
- Override `unlisted?` (or set `unlisted: true` in the route setting for API tools) to hide a tool from `tools/list` and the AI Catalog picker while keeping it callable via `tools/call`; use this to stage a tool before it is ready to be advertised. A custom agent that selected the tool before it was unlisted keeps it: `tools/list` returns an unlisted tool named in `X-Gitlab-Enabled-Mcp-Server-Tools`, but only to a token with the `ai_workflows` scope.
- DO NOT mark a tool `unlisted?` to keep users from calling it; unlisting hides the tool but does not block it, because an agent created through the API can still name it and receive it.
- Keep `unlisted?` static; DO NOT drive it from a per-user or credential-dependent check because the AI Catalog picker cannot evaluate one.

### Categorizing Tool Errors

- Pass a `reason:` symbol to `Response.error` whenever the tool knows why it failed; use `BAD_REQUEST` for missing or invalid arguments, `UNAUTHORIZED` for access denials (keep the message vague), `NOT_FOUND` for genuinely absent resources or null GraphQL data, and `ERROR` (the default) for backend failures. DO NOT pass a reason when a response merely failed to find an expected key in an otherwise successful payload.
- Rely on `ResourceFinder#find_project!` and `#find_group!` to categorize project and group lookup failures (`ResourceNotFoundError` → `NOT_FOUND`, `ResourceForbiddenError` → `UNAUTHORIZED`); DO NOT add a separate `reason:` for those failures.
- Forward the inner result's reason with `Response.error_reason(response)` when a tool's error wraps another tool's result, instead of building the error without a reason; read `result[:reason]` instead to keep your own default for inner failures that carry no reason.
- Give each entry in a wrapper's table of known refusal messages its own `reason:` and read it with `fetch`, because a route-backed inner tool derives its reason from the HTTP status, which is not always the real cause.

### Declaring Annotations

- Declare the `title` (sentence case), `readOnlyHint`, `idempotentHint`, and `openWorldHint` annotations on every tool, and also `destructiveHint` on write tools; add them in `annotations:` in the `register_version` metadata for custom, GraphQL, and aggregated tools, or in `route_setting :mcp` for API tools. `ApiTool` does not infer `readOnlyHint` from the HTTP method, and `spec/services/mcp/tools/annotation_coverage_spec.rb` fails CI when `title`, `readOnlyHint`, `idempotentHint`, or `openWorldHint` is missing.
- Set `readOnlyHint` to `true` for tools that only read data and `false` for tools that write it; governance (`Ai::ToolRules::GovernedMcpTools`) reads `readOnlyHint` and `destructiveHint` to classify a tool, and a tool without `readOnlyHint` falls back to the most restrictive classification. Treat `title`, `idempotentHint`, and `openWorldHint` as client information only, with no effect on governance or pre-approval.
- Set `destructiveHint` to `true` if any action closes, deletes, replaces, or clears state, or lets an agent continue without further confirmation (governance then classifies the tool as Destroy, even when it also declares `readOnlyHint: true`); set it to `false` only when every action is additive, like creating a branch or forking a project. If the tool's `tool_aliases` name GitLab Duo Agent Platform tools, the rules on those tools govern it instead (e.g., `save_merge_request` declares `destructiveHint: true` but is governed as Write).
- Set `idempotentHint` to `true` for read-only tools, and for write tools only when a repeated call has no extra effect. Set `openWorldHint` to `true` only when one call can start or complete a CI pipeline or an agent session.

### Declaring a Toolset

- Declare exactly one toolset from `Mcp::Tools::Toolsets::ALL` on every tool; add `toolset: :symbol` to the `register_version` metadata for custom, GraphQL, and aggregated tools, or to `route_setting :mcp` for API tools (enforced in CI by `spec/services/mcp/tools/toolset_coverage_spec.rb` — a missing or invalid declaration fails CI).
- Return HTTP 400 for unknown toolset names in `X-Gitlab-Enabled-Mcp-Server-Toolsets`; warn and ignore unknown tool names in `X-Gitlab-Enabled-Mcp-Server-Tools` to support clients across GitLab editions and versions.

### Declaring a Human-Readable Description

- Declare a human-readable description on every listed tool (the AI Catalog tool picker shows it as a tooltip), separate from the LLM-facing `description`; keep it to one short sentence of at most 160 characters (`Ai::Catalog::ToolDescription::MAX_LENGTH`). Add `human_description:` to the `register_version` metadata for custom, GraphQL, and aggregated tools; for REST API tools, the summary in the route's `desc` block serves as both. Exception: unlisted tools do not need one.

### Splitting Actions Out of Aggregated Tools

- When splitting a collection-reading action out of an aggregated tool into a dedicated `list_` tool, add a `[Removed]` entry to the old tool's history block on its toolset page. Find that page in the [MCP server tools index](https://docs.gitlab.com/user/model_context_protocol/mcp_server_tools/). Name the action and its destination. Add an `[Introduced]` entry for the new tool.

### Custom Tool Implementation

- For tools with distinct functionality that should remain separate from API exposure, define a standalone class inheriting from `Base::CustomService`.

### Fine-Grained Token Authorization

- Override `granular_permissions` on every new custom tool; the default empty list denies every fine-grained token. Use the assignable permission the matching REST endpoint checks, not the `auth_ability` policy ability (e.g., `GetJobService` uses the `read_build` ability and the `read_job` permission); a name that is not an assignable permission makes every call fail with `Tool execution failed`.
- Resolve `granular_boundary(target)` to the same project or group that the tool's `container_arguments` names; the default handles projects, groups, and objects responding to `project`, so override it for other targets. Return a `Project`, `Group`, `:user`, or `:instance`; DO NOT return a `User` or `:all_memberships` (no token scope matches, so every fine-grained token is denied).
- Return `true` from `skip_granular_token_authorization?` only for tools that return no user data (e.g., `GetServerVersionService`); marking a tool `ungovernable!` does not exempt it from the token check.
- Cover custom tools with the `'an MCP custom tool authorizing granular tokens'` shared example (requires `service`, `tool_params`, `current_user`, and `boundary_resource`); in service specs, set a token with `service.set_cred(current_user: user, access_token: token)`, because the check fails without one.
- Add a context for every new custom and GraphQL tool to `spec/requests/api/mcp/granular_token_authorization_spec.rb`, which checks that a fine-grained token (granting `execute_mcp_tool` at user level plus the tool's permissions via `additional_scopes`) is denied without the tool's permissions and allowed with them.
- Ensure every GraphQL type and mutation reached by a GraphQL tool's operation has an `authorize_granular_token` directive, because GraphQL denies fine-grained tokens on types without one; types still missing one are listed in `config/authz/graphql/authorization_todo.txt`. Add a missing directive in a separate merge request first, since it changes what every fine-grained token can reach and needs its own authorization review (see the [GraphQL implementation guide](https://docs.gitlab.com/development/permissions/granular_access/graphql_implementation_guide/)).
- Call `authorize_granular_token!(resource, permissions, not_found_message:)` from `Mcp::Tools::Concerns::GranularTokenAuthorization` before any work a GraphQL-backed service does outside GraphQL (e.g., calling a Rails service directly); use the permission the matching REST endpoint or GraphQL mutation checks (see `SaveMergeRequestReviewService` and `SavePipelineService`).

### Development Environment and Debugging

- Enable and configure HTTPS in GDK, install `node` and `mcp-remote` globally (not the GDK-bundled version), and connect an AI assistant to the MCP server before developing MCP tools.
- Add `--debug` to the `mcp-remote` command for detailed logging; view MCP server logs in the Output panel under `MCP:SERVERNAME`.
- Clear `~/.mcp-auth` as a last resort to reset stored `mcp-remote` credentials when encountering authentication issues after switching branches.
- Use [MCP Inspector](https://modelcontextprotocol.io/legacy/tools/inspector) (`npx -y @modelcontextprotocol/inspector npx`) for interactive testing and debugging of MCP servers.
- Use the `gitlab-mcp-tool-builder` skill (located at `.claude/skills/gitlab-mcp-tool-builder/`) to scaffold a GraphQL-backed MCP tool; if the skill and the guidelines disagree, follow the guidelines and update the skill.

## Authoritative sources

For the full picture, see:

- doc/development/duo_agent_platform/mcp/_index.md
- doc/development/duo_agent_platform/mcp/graphql_integration.md

