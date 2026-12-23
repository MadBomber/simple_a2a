# Models

All model classes live under `A2A::Models` and inherit from `A2A::Models::Base`, which provides a lightweight attribute DSL with camelCase JSON serialization.

## Part

The atomic content unit in a message or artifact.

```ruby
A2A::Models::Part.text("hello")                               # text part
A2A::Models::Part.json({ key: "value" })                      # JSON data part
A2A::Models::Part.from_url("https://…", media_type: "image/png")  # URL reference
A2A::Models::Part.binary(File.binread("file.pdf"),
                          media_type: "application/pdf",
                          filename: "file.pdf")                # base64-encoded binary
```

| Attribute | Type | Description |
|---|---|---|
| `text` | String | Plain text content |
| `data` | Hash | Structured JSON data |
| `url` | String | URL reference |
| `raw` | String | Base64-encoded binary |
| `media_type` | String | MIME type |
| `filename` | String | Suggested filename |
| `metadata` | Hash | Arbitrary metadata |

**Predicates:** `#text?`, `#json?`, `#url?`, `#raw?`, `#valid?`  
**Decoding:** `#decoded_bytes` → binary string (Base64 decode of `raw`)

---

## Message

A message from a user or agent, composed of one or more Parts.

```ruby
A2A::Models::Message.user("hello")                        # user message with text part
A2A::Models::Message.user("prefix", Part.text("…"))      # mixed content
A2A::Models::Message.agent("I understand")                # agent message
```

| Attribute | Type | Required | Description |
|---|---|---|---|
| `message_id` | String | auto | UUID, auto-generated |
| `role` | String | yes | `Types::Role::USER` or `Types::Role::AGENT` |
| `parts` | [Part] | yes | Content parts |
| `context_id` | String | | Task context ID |
| `task_id` | String | | Task this message belongs to |
| `reference_task_ids` | [String] | | Related task IDs |
| `metadata` | Hash | | Arbitrary metadata |

**Predicates:** `#user?`, `#agent?`, `#valid?`  
**Helper:** `#text_content` → concatenates all text parts with newlines

---

## Artifact

A structured output produced by an agent.

```ruby
A2A::Models::Artifact.new(
  name:  "report",
  parts: [A2A::Models::Part.text("The answer is 42")]
)
```

| Attribute | Type | Description |
|---|---|---|
| `artifact_id` | String | UUID, auto-generated |
| `name` | String | Artifact identifier |
| `description` | String | Human-readable description |
| `parts` | [Part] | Content parts |
| `metadata` | Hash | Arbitrary metadata |
| `extensions` | Array | Protocol extension data |

Note: `append` and `last_chunk` are **not** Artifact attributes — they are parameters on `ctx.emit_artifact(artifact, append:, last_chunk:)` and on `TaskArtifactUpdateEvent`.

---

## Task

Represents a unit of work. The server creates one for each message that does not name an existing task.

```ruby
task = A2A::Models::Task.new(
  status: A2A::Models::TaskStatus.new(state: A2A::Models::Types::TaskState::SUBMITTED)
)
```

| Method | Description |
|---|---|
| `task.start!` | Transition to `working` |
| `task.complete!(artifacts: […])` | Transition to `completed`, attach artifacts |
| `task.fail!(message: "…")` | Transition to `failed` |
| `task.cancel!` | Transition to `canceled` |
| `task.reject!(message: "…")` | Transition to `rejected` |
| `task.require_input!` | Transition to `input_required` |
| `task.require_auth!` | Transition to `auth_required` |
| `task.terminal?` | True if state is completed/failed/canceled/rejected |
| `task.interrupted?` | True if state is input_required/auth_required |
| `task.state` | Current state string |

---

## TaskStatus

Attached to every Task. Created automatically on transition.

| Attribute | Type | Description |
|---|---|---|
| `state` | String | One of the `Types::TaskState` constants |
| `message` | Message | Optional status message; a String is wrapped in an agent message |
| `timestamp` | String | ISO 8601, UTC with milliseconds, set automatically |

---

## Types

```ruby
A2A::Models::Types::TaskState::SUBMITTED      # => "TASK_STATE_SUBMITTED"
A2A::Models::Types::TaskState::WORKING        # => "TASK_STATE_WORKING"
A2A::Models::Types::TaskState::COMPLETED      # => "TASK_STATE_COMPLETED"
A2A::Models::Types::TaskState::FAILED         # => "TASK_STATE_FAILED"
A2A::Models::Types::TaskState::CANCELED       # => "TASK_STATE_CANCELED"
A2A::Models::Types::TaskState::REJECTED       # => "TASK_STATE_REJECTED"
A2A::Models::Types::TaskState::INPUT_REQUIRED # => "TASK_STATE_INPUT_REQUIRED"
A2A::Models::Types::TaskState::AUTH_REQUIRED  # => "TASK_STATE_AUTH_REQUIRED"

A2A::Models::Types::TaskState.terminal?(state)    # => true/false
A2A::Models::Types::TaskState.interrupted?(state) # => true/false
A2A::Models::Types::TaskState.active?(state)      # => true/false

A2A::Models::Types::Role::USER   # => "ROLE_USER"
A2A::Models::Types::Role::AGENT  # => "ROLE_AGENT"
```

---

## AgentCard

Describes an agent's identity and capabilities for discovery.

```ruby
card = A2A::Models::AgentCard.new(
  name:         "MyAgent",
  version:      "1.0",
  description:  "An example agent",
  capabilities: A2A::Models::AgentCapabilities.new(streaming: true),
  skills:       [A2A::Models::AgentSkill.new(name: "greet", description: "Says hello", tags: ["demo"])],
  supported_interfaces: [A2A::Models::AgentInterface.new(url: "http://localhost:9292")]
)
```

| Attribute | Default | Description |
|---|---|---|
| `name`, `description`, `version` | | Required |
| `capabilities` | | `AgentCapabilities`, required |
| `skills` | | [`AgentSkill`], required |
| `supported_interfaces` | | [`AgentInterface`], required, in order of preference |
| `default_input_modes`, `default_output_modes` | `["text/plain"]` | Media types |
| `provider` | | `AgentProvider` with `organization` and `url` |
| `security_schemes` | | Hash of name → `SecurityScheme` |
| `security_requirements` | | e.g. `[{ "schemes" => { "bearer" => { "list" => [] } } }]` |
| `documentation_url`, `icon_url` | | |
| `signatures` | | [`AgentCardSignature`]; not created or verified by the library |

`card.valid?` tells whether the required fields are there.

### AgentCapabilities

| Attribute | Type | Default | Description |
|---|---|---|---|
| `streaming` | Boolean | false | Supports `SendStreamingMessage` |
| `push_notifications` | Boolean | false | Supports webhook push |
| `extended_agent_card` | Boolean | false | Serves another card to authenticated clients (`GetExtendedAgentCard`) |
| `extensions` | [AgentExtension] | | `uri`, `description`, `required`, `params` |

### AgentSkill

| Attribute | Required | Description |
|---|---|---|
| `id` | auto | Derived from the name unless given |
| `name` | yes | |
| `description` | yes | |
| `tags` | yes | At least one |
| `examples` | | Example prompts |
| `input_modes`, `output_modes` | | Override the card's defaults |
| `security_requirements` | | Override the card's |

### AgentInterface

| Attribute | Default | Description |
|---|---|---|
| `url` | | Endpoint URL, required |
| `protocol_binding` | `"JSONRPC"` | Also `"GRPC"` or `"HTTP+JSON"`, if you serve those yourself |
| `protocol_version` | `"1.0"` | Add a second interface with `"0.3"` to advertise that as well |
| `tenant` | | |

### SecurityScheme

Describes what clients must present. Checking it is up to your Rack middleware.

```ruby
A2A::Models::SecurityScheme.http(scheme: "bearer", bearer_format: "JWT")
A2A::Models::SecurityScheme.api_key(location: "header", name: "X-API-Key")
A2A::Models::SecurityScheme.oauth2(flows: { … })
A2A::Models::SecurityScheme.open_id_connect(open_id_connect_url: "https://…")
A2A::Models::SecurityScheme.mutual_tls
```

---

## Events

Events are emitted during streaming (`SendStreamingMessage`) and via push notifications.

### TaskStatusUpdateEvent

```ruby
A2A::Models::TaskStatusUpdateEvent.new(
  task_id:    task.id,
  context_id: task.context_id,
  status:     task.status
)
```

`event.final?` is true once the task has ended or is interrupted.

### TaskArtifactUpdateEvent

```ruby
A2A::Models::TaskArtifactUpdateEvent.new(
  task_id:    task.id,
  context_id: task.context_id,
  artifact:   artifact,
  append:     false,
  last_chunk: false
)
```

---

## Push notification models

### TaskPushNotificationConfig

| Attribute | Description |
|---|---|
| `url` | Webhook URL, required |
| `id`, `task_id` | Set by the server |
| `token` | Sent back in `X-A2A-Notification-Token` |
| `authentication` | `AuthenticationInfo` |

### AuthenticationInfo

| Attribute | Description |
|---|---|
| `scheme` | HTTP authentication scheme, such as `"Bearer"` |
| `credentials` | Sent after the scheme in `Authorization`; for `Bearer` without credentials `PushSender` signs a JWT |
