#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage: bundle exec ruby examples/08_interrupted_states/client.rb
#
# Start the server first:
#   bundle exec ruby examples/08_interrupted_states/server.rb
#
# What this demo shows:
#
#   Scenario A — input_required (OrderAgent):
#     Turn 1: client sends an initial request → agent pauses with input_required
#             and a question in status.message
#     Turn 2: client reads the question, sends the answer with the
#             task's ID → agent completes the task
#
#   Scenario B — auth_required (VaultAgent):
#     Turn 1: client requests protected data → agent pauses with auth_required
#     Turn 2: client sends the wrong token → agent stays in auth_required
#     Turn 3: client sends the correct token → agent completes the task
#
# Each turn is a separate SendMessage call. A follow-up carries the task's
# ID, so all turns of a scenario belong to one task.

require_relative "../common_config"

BASE_URL  = "http://localhost:9292"
ORDER_URL = "#{BASE_URL}/order"
VAULT_URL = "#{BASE_URL}/vault"

def divider = puts("─" * 60)

# Sends one turn; pass the task to continue it.
def say(client, text, task: nil)
  client.send_message(
    message:    A2A::Models::Message.user(text),
    task_id:    task&.id,
    context_id: task&.context_id
  )
end

def show_task(label, task)
  state   = task.status.state
  message = task.status.message
  artifact = task.artifacts&.first&.parts&.first&.text

  puts "  [#{label}] state=#{state}"
  puts "            agent says: #{message}"  if message
  puts "            result:     #{artifact}" if artifact
end

# ---------------------------------------------------------------------------
# Scenario A — input_required
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  === Scenario A: input_required (OrderAgent) ===

HEREDOC

order = A2A.client(url: ORDER_URL)


# Turn 1 — agent doesn't know what to make yet
task_a1 = say(order, "I'd like to place an order")
show_task("turn 1", task_a1)

abort "Expected input_required, got #{task_a1.status.state}" unless task_a1.status.state == A2A::Models::Types::TaskState::INPUT_REQUIRED

puts <<~HEREDOC

  Client reads the question and answers: 'pasta'

HEREDOC

# Turn 2 — client answers with the task's ID
task_a2 = say(order, "pasta", task: task_a1)
show_task("turn 2", task_a2)

divider

# ---------------------------------------------------------------------------
# Scenario B — auth_required (with a wrong token first)
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  === Scenario B: auth_required (VaultAgent) ===

HEREDOC

vault  = A2A.client(url: VAULT_URL)


# Turn 1 — agent demands a token
task_b1 = say(vault, "show me the secret data")
show_task("turn 1", task_b1)

abort "Expected auth_required, got #{task_b1.status.state}" unless task_b1.status.state == A2A::Models::Types::TaskState::AUTH_REQUIRED

puts <<~HEREDOC

  Client sends the wrong token: 'wrong-token'

HEREDOC

# Turn 2 — wrong token; agent stays blocked
task_b2 = say(vault, "wrong-token", task: task_b1)
show_task("turn 2", task_b2)

abort "Expected auth_required, got #{task_b2.status.state}" unless task_b2.status.state == A2A::Models::Types::TaskState::AUTH_REQUIRED

puts <<~HEREDOC

  Client sends the correct token: 'open-sesame'

HEREDOC

# Turn 3 — correct token; agent unlocks
task_b3 = say(vault, "open-sesame", task: task_b2)
show_task("turn 3", task_b3)

divider

# ---------------------------------------------------------------------------
# Verification
# ---------------------------------------------------------------------------
a_paused   = task_a1.status.state == A2A::Models::Types::TaskState::INPUT_REQUIRED
a_asked    = task_a1.status.message&.text_content&.include?("Options:")
a_same     = task_a2.id == task_a1.id
a_complete = task_a2.status.state == A2A::Models::Types::TaskState::COMPLETED
a_artifact = task_a2.artifacts&.first&.parts&.first&.text&.include?("pasta")

b_blocked1  = task_b1.status.state == A2A::Models::Types::TaskState::AUTH_REQUIRED
b_blocked2  = task_b2.status.state == A2A::Models::Types::TaskState::AUTH_REQUIRED
b_complete  = task_b3.status.state == A2A::Models::Types::TaskState::COMPLETED
b_artifact  = task_b3.artifacts&.first&.parts&.first&.text&.include?("treasure")

all_ok = a_paused && a_asked && a_same && a_complete && a_artifact &&
         b_blocked1 && b_blocked2 && b_complete && b_artifact

puts <<~HEREDOC

  === Verification ===
    [order] turn 1 paused with input_required : #{a_paused   ? 'PASS' : 'FAIL'}
    [order] turn 1 included a question        : #{a_asked    ? 'PASS' : 'FAIL'}
    [order] both turns belong to one task     : #{a_same     ? 'PASS' : 'FAIL'}
    [order] turn 2 completed after answer     : #{a_complete ? 'PASS' : 'FAIL'}
    [order] turn 2 artifact mentions pasta    : #{a_artifact ? 'PASS' : 'FAIL'}

    [vault] turn 1 paused with auth_required  : #{b_blocked1 ? 'PASS' : 'FAIL'}
    [vault] turn 2 stayed blocked (bad token) : #{b_blocked2 ? 'PASS' : 'FAIL'}
    [vault] turn 3 completed after good token : #{b_complete ? 'PASS' : 'FAIL'}
    [vault] turn 3 artifact contains secret   : #{b_artifact ? 'PASS' : 'FAIL'}

HEREDOC
puts(all_ok ? "All assertions passed." : "One or more assertions failed.")
