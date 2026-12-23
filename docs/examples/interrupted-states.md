# 08 Interrupted States

**Run it:**

```bash
bundle exec ruby examples/run 08_interrupted_states
```

**What it shows:** `input_required` and `auth_required` — the two interrupted task states — with multi-turn conversations that resume one task.

---

## Files

| File | Purpose |
|---|---|
| `examples/08_interrupted_states/server.rb` | Two agents: `OrderAgent` (`input_required`) and `VaultAgent` (`auth_required`) |
| `examples/08_interrupted_states/client.rb` | Drives two separate multi-turn conversations, each as a sequence of `SendMessage` calls |

---

## The scenario

Two independent conversation threads run in sequence:

**Thread A — `input_required`**

1. Client sends "start order" → server returns `input_required` asking "what would you like?"
2. Client answers "pasta", naming the task → server returns `completed` with the order confirmation.

**Thread B — `auth_required`**

1. Client sends "get secret" → server returns `auth_required`.
2. Client sends wrong token → server stays in `auth_required` (repeated challenge).
3. Client sends correct token → server returns `completed` with the protected data.

---

## Key concept — resuming a task

Each turn is a separate `SendMessage` call. A follow-up carries the ID of the task it continues:

```ruby
# Turn 1
task = client.send_message(message: A2A::Models::Message.user("I'd like to place an order"))
task.status.state          # => "TASK_STATE_INPUT_REQUIRED"
task.status.message.to_s   # => "What would you like to order? …"

# Turn 2
task = client.send_message(message: A2A::Models::Message.user("pasta"), task_id: task.id)
task.status.state          # => "TASK_STATE_COMPLETED"
```

---

## Server — telling the turns apart

A follow-up reaches the executor as an `A2A::Server::ResumeContext`, so the executor keeps no state of its own:

```ruby
class OrderExecutor < A2A::Server::AgentExecutor
  def call(ctx)
    if ctx.is_a?(A2A::Server::ResumeContext)
      take_order(ctx.task, ctx.resume_message.text_content.strip.downcase)
    else
      ctx.task.require_input!(message: "What would you like to order? Options: #{MENU.join(', ')}")
    end
  end
end
```

The `VaultAgent` follows the same pattern with `require_auth!` and a token check that stays in `auth_required` on a wrong value, demonstrating that the interrupted state is non-terminal and resumable.

---

## Protocol coverage

| Spec section | What the demo shows |
|---|---|
| `input_required` state | Task transitions to an interrupted state; `status.message` carries the question |
| `auth_required` state | Task blocks until the client provides valid credentials |
| Multi-turn conversations | Each follow-up is a `SendMessage` carrying the task's ID |
| `Message.task_id` | The server resumes the task it names and passes the executor a `ResumeContext` |
| `TaskState` interrupted vs terminal | `input_required` and `auth_required` are non-terminal; the task can still complete |
| Rejection on bad auth | VaultAgent stays in `auth_required` on a wrong token, demonstrating repeated challenge |
