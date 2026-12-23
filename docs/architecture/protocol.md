# Protocol Details

`simple_a2a` implements the [A2A 1.0 specification](https://a2a-protocol.org/latest/specification/) and accepts 0.3 requests.

| | |
|---|---|
| JSON-RPC binding | Supported |
| gRPC and HTTP+JSON bindings | Not implemented |
| Agent card signatures | Carried in the card, but neither created nor verified |

## Transport

Operations are **JSON-RPC 2.0 over HTTP POST** to one endpoint, the agent's URL. The AgentCard is served at `GET /.well-known/agent-card.json`.

### Request

```http
POST / HTTP/1.1
A2A-Version: 1.0
Content-Type: application/json

{
  "jsonrpc": "2.0",
  "id": "abc-123",
  "method": "SendMessage",
  "params": {
    "message": {
      "messageId": "msg-1",
      "role": "ROLE_USER",
      "parts": [{ "text": "hello" }]
    }
  }
}
```

### Response

```json
{
  "jsonrpc": "2.0",
  "id": "abc-123",
  "result": {
    "task": {
      "id": "task-uuid",
      "contextId": "ctx-uuid",
      "status": { "state": "TASK_STATE_COMPLETED", "timestamp": "2026-01-01T00:00:00.000Z" },
      "artifacts": [{ "artifactId": "a-1", "parts": [{ "text": "Echo: hello" }] }]
    }
  }
}
```

## Methods

| 1.0 method | 0.3 method | Description |
|---|---|---|
| `SendMessage` | `message/send` | Send a message; returns when the task ends or needs input |
| `SendStreamingMessage` | `message/stream` | Send a message, stream events via SSE |
| `GetTask` | `tasks/get` | Retrieve a task by ID |
| `ListTasks` | — | List tasks, filtered and paged |
| `CancelTask` | `tasks/cancel` | Cancel a task that has not ended |
| `SubscribeToTask` | `tasks/resubscribe` | Attach an SSE stream to a task that has not ended |
| `CreateTaskPushNotificationConfig` | `tasks/pushNotificationConfig/set` | Register a webhook |
| `GetTaskPushNotificationConfig` | `tasks/pushNotificationConfig/get` | Retrieve a webhook |
| `ListTaskPushNotificationConfigs` | `tasks/pushNotificationConfig/list` | List a task's webhooks |
| `DeleteTaskPushNotificationConfig` | `tasks/pushNotificationConfig/delete` | Remove a webhook |
| `GetExtendedAgentCard` | `agent/getAuthenticatedExtendedCard` | The card for authenticated clients |

### SendMessage configuration

| Field | Effect |
|---|---|
| `returnImmediately` | Answer at once with the task as it stands, while the agent works on |
| `historyLength` | How many of the latest messages to include; 0 for none |
| `taskPushNotificationConfig` | Webhook to register with the new task |
| `acceptedOutputModes` | Available to the executor; not enforced |

### ListTasks

Newest first. Filters: `contextId`, `status`, `statusTimestampAfter`. `pageSize` is 1–100 (default 50); pass `nextPageToken` back as `pageToken` until it is empty. Artifacts are left out unless `includeArtifacts` is true.

## Version negotiation

The version comes from the `A2A-Version` header, or an `A2A-Version` query parameter.

| Requested | Served as |
|---|---|
| `1.0`, `1.0.x` | 1.0 |
| `0.3`, `0.3.x` | 0.3 |
| nothing | 0.3, as the specification requires |
| anything else | `VERSION_NOT_SUPPORTED` error |

A client that uses 1.0 method names without the header gets a `METHOD_NOT_FOUND` error that mentions the header.

The agent card served without a version header carries both the 1.0 and the 0.3 fields, so clients of either version can read it.

## Error codes

| Code | Constant | Description |
|---|---|---|
| -32700 | `PARSE_ERROR` | Invalid JSON |
| -32600 | `INVALID_REQUEST` | Not a valid JSON-RPC 2.0 object |
| -32601 | `METHOD_NOT_FOUND` | Unknown method |
| -32602 | `INVALID_PARAMS` | Missing or invalid parameters |
| -32603 | `INTERNAL_ERROR` | Unhandled server error |
| -32001 | `TASK_NOT_FOUND` | No task with the given ID |
| -32002 | `TASK_NOT_CANCELABLE` | Task has already ended |
| -32003 | `PUSH_NOT_SUPPORTED` | The card does not declare push notifications |
| -32004 | `UNSUPPORTED_OPERATION` | For example, streaming from an agent that does not declare it, or a message to a task that has ended |
| -32005 | `CONTENT_TYPE_NOT_SUPPORTED` | Not raised by the library; available to executors |
| -32006 | `INVALID_AGENT_RESPONSE` | |
| -32007 | `EXTENDED_CARD_NOT_CONFIGURED` | The card declares an extended card but the server has none |
| -32008 | `EXTENSION_REQUIRED` | The client did not declare an extension the agent requires |
| -32009 | `VERSION_NOT_SUPPORTED` | Unsupported `A2A-Version` |

A2A errors carry a `google.rpc.ErrorInfo` in `data`, and invalid parameters a `google.rpc.BadRequest` naming the field.

## Task lifecycle

```
TASK_STATE_SUBMITTED
    │
    ▼
TASK_STATE_WORKING
    │
    ├──→ TASK_STATE_COMPLETED       (terminal)
    ├──→ TASK_STATE_FAILED          (terminal)
    ├──→ TASK_STATE_CANCELED        (terminal)
    ├──→ TASK_STATE_REJECTED        (terminal)
    ├──→ TASK_STATE_INPUT_REQUIRED  (interrupted — waiting for the user)
    └──→ TASK_STATE_AUTH_REQUIRED   (interrupted — waiting for credentials)
```

Elsewhere in these pages states go by their short names: `working`, `completed` and so on.

A message whose `taskId` names an interrupted task resumes it. A message to a task that has ended, or that is still running, is refused with `UNSUPPORTED_OPERATION`; one whose `contextId` differs from the task's gets `INVALID_PARAMS`.

## Streaming (SSE)

`SendStreamingMessage` and `SubscribeToTask` answer with `text/event-stream`. Each event is a JSON-RPC response whose result has one member naming the kind of event. The first is always the task as it stands:

```
data: {"jsonrpc":"2.0","id":"1","result":{"task":{"id":"…","contextId":"…","status":{"state":"TASK_STATE_SUBMITTED"}}}}

data: {"jsonrpc":"2.0","id":"1","result":{"statusUpdate":{"taskId":"…","contextId":"…","status":{"state":"TASK_STATE_WORKING"}}}}

data: {"jsonrpc":"2.0","id":"1","result":{"artifactUpdate":{"taskId":"…","contextId":"…","artifact":{…},"append":false,"lastChunk":true}}}

data: {"jsonrpc":"2.0","id":"1","result":{"statusUpdate":{"taskId":"…","contextId":"…","status":{"state":"TASK_STATE_COMPLETED"}}}}
```

The stream closes when the task ends or is interrupted; 1.0 has no `final` flag. Any number of clients may subscribe to the same task. Subscribing to a task that has ended is an `UNSUPPORTED_OPERATION` error.

## Extensions

Declare extensions in the card's capabilities. If one is `required`, the server refuses clients that do not list its URI in their `A2A-Extensions` header:

```ruby
A2A::Models::AgentCapabilities.new(
  extensions: [A2A::Models::AgentExtension.new(uri: "https://example.com/ext/v1", required: true)]
)

A2A.client(url: url, extensions: ["https://example.com/ext/v1"])
```
