# 06 Push Notifications

**Run it:**

```bash
bundle exec ruby examples/run 06_push_notifications
```

**What it shows:** the full push notification CRUD cycle — registering a webhook, confirming it, receiving out-of-band task events, then deleting the config.

---

## Files

| File | Purpose |
|---|---|
| `examples/06_push_notifications/server.rb` | `PushExecutor`, which only emits status events, and a server with a `PushSender` |
| `examples/06_push_notifications/client.rb` | Runs a local WEBrick webhook receiver on port 9293, submits a task, and exercises all four push-notification RPC methods |

---

## The scenario

The client holds no persistent connection. Instead:

1. It starts a local HTTP receiver on port 9293 backed by a `Queue`.
2. It submits a task with `return_immediately: true` and gets the task back while the agent is still working.
3. It registers the webhook URL with `create_push_config`, and confirms it with `get_push_config` and `list_push_configs`.
4. The server posts each event the executor emits to the webhook.
5. The main thread reads the queue until a status event reports that the task has ended.
6. It removes the config with `delete_push_config`.

---

## Server design

The executor needs no push code. The server delivers whatever it emits:

```ruby
A2A.server(
  agent_card:  card,   # declares push_notifications: true
  executor:    PushExecutor.new,
  push_sender: A2A::Server::PushSender.new(allow_private_networks: true)
).run
```

`allow_private_networks` is needed because this webhook is on localhost. Leave it off in production.

---

## Client design

```ruby
task = client.send_message(
  message:       A2A::Models::Message.user("run push demo"),
  configuration: A2A::Models::SendMessageConfiguration.new(return_immediately: true)
)
config = client.create_push_config(
  task.id, A2A::Models::TaskPushNotificationConfig.new(url: "http://localhost:9293/webhook")
)

loop do
  event = A2A::Models::StreamResponse.from_hash(queue.pop).payload
  break if event.is_a?(A2A::Models::TaskStatusUpdateEvent) && event.final?
end

client.delete_push_config(task.id, config.id)
```

---

## Protocol coverage

| Spec section | What the demo shows |
|---|---|
| `CreateTaskPushNotificationConfig` | Client registers a webhook URL for the task |
| `GetTaskPushNotificationConfig` | Client retrieves the config by task and config ID |
| `ListTaskPushNotificationConfigs` | Client lists the task's webhooks |
| `DeleteTaskPushNotificationConfig` | Client removes the config; list confirms zero configs remain |
| `TaskPushNotificationConfig` model | `url`, with optional `token` and `authentication` |
| `PushSender` | Server posts every event to the webhook as a `StreamResponse` |
| `AgentCapabilities.push_notifications` | `true` in the agent card; server rejects push RPC calls if `false` |
| Out-of-band delivery | Client receives progress updates without maintaining any persistent connection |
