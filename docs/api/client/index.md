# Client API

## Client::Base

Synchronous JSON-RPC client backed by `async/http`. Works inside or outside an async reactor.

```ruby
client = A2A.client(url: "http://localhost:9292")
# or
client = A2A::Client::Base.new(
  url:     "http://localhost:9292",
  headers: { "Authorization" => "Bearer token" },
  protocol_version: "1.0",   # or "0.3" for a server that has not moved on
  extensions: []             # URIs of the extensions this client supports
)
```

### Methods

#### `#agent_card` → `A2A::Models::AgentCard`

Fetches and parses the AgentCard from `GET /.well-known/agent-card.json`.

```ruby
card = client.agent_card
puts card.name
puts card.capabilities.streaming
```

#### `#send_message(message:, …)` → `A2A::Models::Task` or `A2A::Models::Message`

Sends a message and waits until the task ends or needs input. An agent may answer with a message instead of a task. Also available as `#send_task`.

```ruby
task = client.send_message(message: A2A::Models::Message.user("hello"))
puts task.status.state   # => "TASK_STATE_COMPLETED"

client.send_message(
  message:       A2A::Models::Message.user("pasta"),
  task_id:       task.id,          # continue this task
  context_id:    task.context_id,  # or start a new task in the same conversation
  metadata:      { source: "web" },
  configuration: A2A::Models::SendMessageConfiguration.new(return_immediately: true, history_length: 5)
)
```

#### `#get_task(task_id, history_length: nil)` → `A2A::Models::Task`

Retrieves a task by ID (`GetTask`). Raises `A2A::TaskNotFoundError` if there is none.

```ruby
task = client.get_task("abc-123")
```

#### `#list_tasks(**filters)` → `A2A::Models::TaskList`

Returns one page of tasks, newest first (`ListTasks`). Not available in 0.3.

```ruby
page = client.list_tasks(
  context_id: "ctx-1",
  status:     A2A::Models::Types::TaskState::COMPLETED,
  status_timestamp_after: Time.now - 3600,
  page_size:  20,
  include_artifacts: true          # left out by default
)
page.each { |t| puts "#{t.id}: #{t.status.state}" }
page.total_size
page = client.list_tasks(page_size: 20, page_token: page.next_page_token) if page.more?
```

#### `#cancel_task(task_id)` → `A2A::Models::Task`

Cancels a non-terminal task (`CancelTask`). Raises `A2A::TaskNotCancelableError` if it has ended.

```ruby
task = client.cancel_task("abc-123")
puts task.status.state  # => "TASK_STATE_CANCELED"
```

#### Push notification configs

`#create_push_config(task_id, config)`, `#get_push_config(task_id, id)`, `#list_push_configs(task_id)` and `#delete_push_config(task_id, id)`; see the [guide](../../guides/push-notifications.md).

#### `#extended_agent_card` → `A2A::Models::AgentCard`

The card for authenticated clients (`GetExtendedAgentCard`).

### Error handling

Errors raise the class that matches the A2A error code, all descended from `A2A::Error`:

```ruby
begin
  client.get_task("no-such-id")
rescue A2A::TaskNotFoundError => e
  puts e.message   # => "Task no-such-id not found"
end
```

---

## Client::SSE

Extends `Client::Base` with streaming support via `SendStreamingMessage`.

```ruby
client = A2A.sse_client(url: "http://localhost:9292")
# or
client = A2A::Client::SSE.new(url: "http://localhost:9292")
```

### `#send_subscribe(message:, **opts, &block)`

Opens an SSE connection and yields events as they arrive. Blocks until the stream closes.

```ruby
client.send_subscribe(message: A2A::Models::Message.user("process this")) do |event|
  case event
  when A2A::Models::Task
    puts "Task: #{event.id}"
  when A2A::Models::TaskStatusUpdateEvent
    puts "Status: #{event.status.state} (final=#{event.final?})"
  when A2A::Models::TaskArtifactUpdateEvent
    puts "Artifact chunk: #{event.artifact.parts.map(&:text).join}"
  end
end
```

Events are instances of:

- `A2A::Models::Task` — always the first event
- `A2A::Models::TaskStatusUpdateEvent`
- `A2A::Models::TaskArtifactUpdateEvent`
- `A2A::Models::Message` — from an agent that answers without a task

Takes the same options as `#send_message`. Also available as `#stream_message`.

### `#resubscribe(task_id:, &block)`

Attaches an SSE stream to an already-running task. The first event yielded to the block is the current Task snapshot (an `A2A::Models::Task`); subsequent events are the live stream.

```ruby
client.resubscribe(task_id: "existing-task-id") do |event|
  case event
  when A2A::Models::Task
    puts "reconnected — state: #{event.state}"
  when A2A::Models::TaskStatusUpdateEvent
    puts "Status: #{event.status.state} (final=#{event.final?})"
  when A2A::Models::TaskArtifactUpdateEvent
    puts "Artifact: #{event.artifact.parts.map(&:text).join}"
  end
end
```

Raises `A2A::UnsupportedOperationError` if the task has ended. Also available as `#subscribe_to_task`.

### Using inside an Async reactor

Both `Base` and `SSE` detect whether they're already inside an `Async` reactor via `Async::Task.current?`. Inside a reactor, they call the underlying `Async::HTTP::Internet` directly. Outside, they wrap the call in `Async { }.wait`.

```ruby
Async do
  client = A2A.client(url: "http://localhost:9292")
  task   = client.send_task(message: A2A::Models::Message.user("hi"))
  puts task.id
end
```
