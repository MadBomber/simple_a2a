# Push Notifications

With push notifications the server calls a webhook of the client's as a task progresses, so the client need not hold a connection open.

## Server setup

Declare the capability and pass a `PushSender`:

```ruby
card = A2A::Models::AgentCard.new(
  # …
  capabilities: A2A::Models::AgentCapabilities.new(push_notifications: true)
)

A2A.server(
  agent_card:  card,
  executor:    MyExecutor.new,
  push_sender: A2A::Server::PushSender.new
).run
```

That is all. Every event the executor emits with `ctx.emit_status` or `ctx.emit_artifact` goes to the task's webhooks as well as to its streams, in order. Results the executor did not emit are delivered when it finishes. Delivery happens in the background and never delays the task.

A failed delivery is logged through `A2A.logger` and not retried.

## Registering a webhook

With the message, so that no event is missed:

```ruby
config = A2A::Models::TaskPushNotificationConfig.new(
  url:            "https://example.com/hook",
  token:          "to-recognize-the-call",
  authentication: A2A::Models::AuthenticationInfo.new(scheme: "Bearer", credentials: "secret")
)

client.send_message(
  message:       A2A::Models::Message.user("go"),
  configuration: A2A::Models::SendMessageConfiguration.new(
    return_immediately: true, task_push_notification_config: config
  )
)
```

Or for a task that exists. A task can have several webhooks:

```ruby
stored = client.create_push_config(task.id, config)   # the server assigns an id
client.get_push_config(task.id, stored.id)
client.list_push_configs(task.id)
client.delete_push_config(task.id, stored.id)
```

## Receiving

The body is the same envelope a stream carries:

```ruby
event = A2A::Models::StreamResponse.from_hash(JSON.parse(body)).payload
# => Task, TaskStatusUpdateEvent, TaskArtifactUpdateEvent or Message
```

| Header | Value |
|---|---|
| `Content-Type` | `application/a2a+json` |
| `X-A2A-Notification-Token` | the config's `token`, if it has one |
| `Authorization` | `<scheme> <credentials>` from the config's `authentication` |

A webhook registered by a 0.3 client receives what 0.3 defines: the whole task, as `application/json`.

## Signed notifications

Given a private key, `PushSender` signs a JWT (RS256) for configs whose scheme is `Bearer` and that have no credentials:

```ruby
A2A::Server::PushSender.new(
  private_key: OpenSSL::PKey::RSA.new(File.read("key.pem")),
  key_id:      "my-key-2026",
  issuer:      "my-agent"
)
```

```json
{
  "iss": "my-agent",
  "iat": 1700000000,
  "exp": 1700000300,
  "payload_hash": "<SHA-256 hex of the request body>"
}
```

Without a key such a notification is not sent, and the failure is logged.

## Private addresses

Webhook URLs come from clients, so `PushSender` refuses those that resolve to a loopback, private or link-local address. Allow them only where every client is trusted, such as in development:

```ruby
A2A::Server::PushSender.new(allow_private_networks: true)
```
