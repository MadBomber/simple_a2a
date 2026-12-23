## [Unreleased]

## [1.0.0] - 2026-12-23

### A2A 1.0

The gem now implements A2A 1.0 (specification v1.0.1, JSON-RPC binding) and speaks real 0.3 to peers
that have not moved on. Earlier releases claimed both but used method names, state names and card
fields from before 0.3, so they could not talk to other implementations. This is a breaking release.

#### Migrating

| Before | Now |
|---|---|
| `AgentCard.new(interfaces:)` | `supported_interfaces:`; `description:` is required |
| `AgentInterface.new(type:, url:, version:)` | `url:`; `protocol_binding:` and `protocol_version:` default to `"JSONRPC"` and `"1.0"` |
| `AgentSkill.new(name:)` | also `description:` and `tags:`; `id:` is derived from the name |
| `AgentSkill` `input_schema`, `output_schema` | removed; see `input_modes`, `output_modes` |
| `AgentProvider.new(name:)` | `organization:` and `url:` |
| `SecurityScheme.new(type: …)` | `SecurityScheme.http`, `.api_key`, `.oauth2`, `.open_id_connect`, `.mutual_tls` |
| `"completed"`, `"input_required"`, `"user"` … | `"TASK_STATE_COMPLETED"`, `"TASK_STATE_INPUT_REQUIRED"`, `"ROLE_USER"` … (constants keep their names) |
| `PushNotificationConfig.new(webhook_url:, authentication_info:)` | `TaskPushNotificationConfig.new(url:, authentication:)` |
| `AuthenticationInfo.new(scheme:, value:, header_name:)` | `scheme:`, `credentials:` |
| `event.final` | `event.final?`, derived from the state |
| stream yields a `Hash` for the snapshot and for errors | yields a `Task` first; errors raise |
| `client.list_tasks` returns an Array | returns one page as an Enumerable `TaskList`, newest first, without artifacts |
| `tasks/send`, `tasks/sendSubscribe`, `tasks/pushNotification/*` | removed; the 1.0 and 0.3 names are accepted |
| streaming always available | the card must declare `streaming: true` |
| executor calls `PushSender#deliver` | the server delivers every emitted event itself |

Unknown keyword arguments to models are ignored, so a card built with the old names raises nothing;
check `card.valid?`.

Tasks saved by an earlier version hold the old state names. Convert or discard them.

### Added

- `Server::BrokerServer` — an agent at the server root that ranks the agents mounted beside it for a
  request; see `examples/12_broker_agent` and `examples/13_custom_broker`.
- Version negotiation by `A2A-Version` header or query parameter; `Compat::V03` for 0.3 clients and
  servers. A request without a version is 0.3, as the specification requires.
- `A2A.client(protocol_version:, extensions:)`.
- A message that names an interrupted task resumes it; the executor gets a `ResumeContext`.
- `SendMessage` configuration: `return_immediately`, `history_length`, `task_push_notification_config`.
- `ListTasks` filters and paging.
- Several webhooks per task, and client methods to manage them.
- `extended_agent_card:` on the server and `#extended_agent_card` on the client.
- Required extensions are enforced.
- The agent card has an `ETag` and `Cache-Control`.
- Error details (`google.rpc.ErrorInfo`, `google.rpc.BadRequest`), and matching exception classes in
  the client.

### Changed

- A task keeps running when its client disconnects.
- An executor that raises leaves its task failed rather than working.
- Error codes: -32007 is now `EXTENDED_CARD_NOT_CONFIGURED`, -32008 `EXTENSION_REQUIRED` and -32009
  `VERSION_NOT_SUPPORTED`.
- Ruby 4.0 or later is required.
- `jwt` 3.3.1 or later is required.

### Security

- `PushSender` refuses webhooks on loopback, private and link-local addresses unless created with
  `allow_private_networks: true`.
- `PushSender` without a private key no longer sends the literal token `no-key`.

## [0.3.1] - 2026-05-12

### Added

- `tasks/send` with the `id` of an interrupted task resumes it.

## [0.3.0] - 2026-05-09

### Added

- `tasks/resubscribe` — attach an SSE stream to an existing running task (A2A `SubscribeToTask`
  operation). The first event is the current Task snapshot (spec requirement); subsequent events
  mirror those emitted by the executor in real time.
- `Client::SSE#resubscribe(task_id:, &block)` — client-side counterpart for `tasks/resubscribe`.
- `Server::TaskBroadcast` — lock-free, fiber-scheduler-aware fan-out broadcaster. Replaces the
  anonymous streaming router and `EventRouter`. Each running task gets one broadcast; each SSE
  subscriber (original or resubscribed) gets its own `RactorQueue`.
- `Server::BroadcastRegistry` — thread-safe `task_id → TaskBroadcast` map held at the App class
  level. Allows `tasks/resubscribe` and `tasks/cancel` to locate a live broadcast.
- `tasks/pushNotification/set|get|delete|list` — push notification config CRUD now fully
  implemented. Configs are stored per task ID in a new `Server::PushConfigStore`; `set` validates
  the task exists and that `webhookUrl` is present before storing.
- `Server::PushConfigStore` — thread-safe in-memory store for `PushNotificationConfig` objects,
  keyed by task ID. One instance is created per `Server::App` automatically.
- `examples/04_resubscribe` — two concurrent SSE subscribers demonstrating snapshot-on-join,
  independent fan-out, and single-completion guarantees.
- `examples/05_cancellation` — three concurrent `tasks/sendSubscribe` streams; one task is
  cancelled mid-flight while the others complete normally.
- `examples/06_push_notifications` — full push notification lifecycle: submit task, register
  webhook, receive out-of-band HTTP POSTs per step, then get/list/delete the config with no
  open SSE connection required.
- `examples/07_agent_chaining` — three agents (`ReverseAgent`, `ShoutAgent`, `PipelineAgent`)
  on one port via `A2A.multi_server`; the pipeline executor chains to the other two agents over
  the protocol, invisible to the client.
- `examples/08_interrupted_states` — `input_required` and `auth_required` interrupted states
  demonstrated with `OrderAgent` (pauses for user input) and `VaultAgent` (blocks on wrong
  token); each follow-up turn is a separate `tasks/send` threaded by `message.context_id`.
- `examples/09_multipart` — all four `Part` types in one artifact: text summary, JSON metadata,
  base64-encoded binary CSV, and URL reference; client uses `text?/json?/raw?/url?` predicates.
- `examples/10_auth_headers` — `headers:` option on `A2A.client` with a Bearer token middleware;
  agent card discovery is public while RPC calls require `Authorization: Bearer <token>`.
- `examples/11_sqlite_storage` — persistent task storage across server restarts via
  `SqliteStorage < A2A::Storage::Base` (WAL mode, mutex, JSON blobs); Brewfile + Gemfile pattern
  keeps SQLite dependency out of the main gem.
- MkDocs documentation pages for examples 05–11 (`cancellation`, `push-notifications`,
  `agent-chaining`, `interrupted-states`, `multipart`, `auth-headers`, `sqlite-storage`).
- `compare_agent2agent.md` — side-by-side comparison of A2A protocol operations at the repo root.

### Changed

- `handle_cancel` now routes cancellation events through the live broadcast so SSE subscribers
  observe the `canceled` state update in real time.
- `Server::Base` and `Server::MultiAgent` no longer create an `EventRouter`; they inject a fresh
  `BroadcastRegistry` into each App subclass instead.
- `Server::Base` now accepts a `push_config_store:` keyword so the executor and the App share
  the same store instance (fixes injection gap).
- README Examples section expanded to an 11-row table; `docs/examples/index.md` rebuilt with
  a 3×4 SVG grid covering all demos.

### Fixed

- Removed phantom `simple_flow` runtime dependency from gemspec.
- Added missing `digest` require (fixes JWT signing in push notification delivery).

### Removed

- `Server::EventRouter` and its `TypedBus`-based pub/sub — superseded by `TaskBroadcast`.
- `typed_bus` runtime dependency — removed entirely.

### Dependencies

- Added `ractor_queue ~> 0.2` runtime dependency (replaces `typed_bus`).

## [0.1.0] - 2026-05-07

- Initial release
