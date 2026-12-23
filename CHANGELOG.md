## [Unreleased]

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
- `jwt` 3.3.1 or later is required.

### Security

- `PushSender` refuses webhooks on loopback, private and link-local addresses unless created with
  `allow_private_networks: true`.
- `PushSender` without a private key no longer sends the literal token `no-key`.

### Earlier unreleased changes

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

### Changed

- `handle_cancel` now routes cancellation events through the live broadcast so SSE subscribers
  observe the `canceled` state update in real time.
- `Server::Base` and `Server::MultiAgent` no longer create an `EventRouter`; they inject a fresh
  `BroadcastRegistry` into each App subclass instead.

### Removed

- `Server::EventRouter` and its `TypedBus`-based pub/sub — superseded by `TaskBroadcast`.
- `typed_bus` runtime dependency — removed entirely.

### Dependencies

- Added `ractor_queue ~> 0.2` runtime dependency (replaces `typed_bus`).

## [0.1.0] - 2026-05-07

- Initial release
