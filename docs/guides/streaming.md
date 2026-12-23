# Streaming Responses

`SendStreamingMessage` keeps the HTTP connection open and streams events as your executor progresses. This is ideal for long-running tasks where the client needs incremental feedback.

## Server side — emitting events

Use `ctx.emit_status` and `ctx.emit_artifact` inside your executor:

```ruby
class StreamingExecutor < A2A::Server::AgentExecutor
  def call(ctx)
    ctx.task.start!
    ctx.emit_status   # publishes TaskStatusUpdateEvent in state working

    # Stream artifact chunks
    ["Thinking… ", "Processing… ", "Done!"].each_with_index do |chunk, i|
      last = i == 2
      artifact = A2A::Models::Artifact.new(
        parts: [A2A::Models::Part.text(chunk)]
      )
      ctx.emit_artifact(artifact, append: i > 0, last_chunk: last)
    end

    ctx.task.complete!
    ctx.emit_status
  end
end
```

### Emit methods

| Method | Publishes |
|---|---|
| `ctx.emit_status` | `TaskStatusUpdateEvent` |
| `ctx.emit_artifact(artifact, append:, last_chunk:)` | `TaskArtifactUpdateEvent` |

The stream closes when the executor returns. A final status the executor did not emit is sent for it, and so are artifacts it only attached to the task. If the executor raises, the task is marked failed and the client's call raises.

The task keeps running if the client disconnects. Artifacts emitted in chunks are not stored; attach the whole artifact with `complete!(artifacts:)` if `GetTask` should return it.

---

## Client side — consuming events

Use `Client::SSE#send_subscribe`:

```ruby
client = A2A.sse_client(url: "http://localhost:9292")

client.send_subscribe(message: A2A::Models::Message.user("go")) do |event|
  case event
  when A2A::Models::Task
    puts "task #{event.id}"      # always first
  when A2A::Models::TaskStatusUpdateEvent
    puts "[status] #{event.status.state}  final=#{event.final?}"
  when A2A::Models::TaskArtifactUpdateEvent
    print event.artifact.parts.map(&:text).join
    $stdout.flush
  end
end
```

The block is called for each parsed SSE event. An agent that answers without a task sends a single `A2A::Models::Message`. Errors raise `A2A::Error` or one of its subclasses.

---

## Resubscribing to an existing task

`SubscribeToTask` lets a client attach a new SSE stream to a task that is already running — useful when a connection drops and the client needs to reconnect without re-sending the original message.

```ruby
client = A2A.sse_client(url: "http://localhost:9292")

# The first event is the Task as it stands.
# Subsequent events are the live stream from the executor.
client.resubscribe(task_id: "existing-task-id") do |event|
  case event
  when A2A::Models::Task
    puts "reconnected — current state: #{event.state}"
  when A2A::Models::TaskStatusUpdateEvent
    puts "[status] #{event.status.state}  final=#{event.final?}"
  when A2A::Models::TaskArtifactUpdateEvent
    print event.artifact.parts.map(&:text).join
  end
end
```

`resubscribe` raises `A2A::TaskNotFoundError` if there is no such task and `A2A::UnsupportedOperationError` if it has ended. For an interrupted task the stream holds the snapshot and closes.

Multiple clients may resubscribe to the same task concurrently — each gets an independent event queue backed by `RactorQueue`.

---

## AgentCard declaration

Advertise streaming support in your AgentCard:

```ruby
capabilities = A2A::Models::AgentCapabilities.new(streaming: true)
```

Without it the server refuses streaming requests. Clients can check `card.capabilities.streaming` before using `send_subscribe` or `resubscribe`.
