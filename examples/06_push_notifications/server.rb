#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage: bundle exec ruby examples/06_push_notifications/server.rb
#
# Demonstrates push notifications: the server delivers out-of-band HTTP POST
# payloads to a client-registered webhook URL as a task progresses, without
# the client needing to hold an open SSE connection.
#
# The server does the delivering: every event the executor emits also goes to
# the webhooks registered for the task. The executor needs no push code.

require_relative "../common_config"

# ---------------------------------------------------------------------------
# Executor — 5-step pipeline; emits a status event after each step.
# ---------------------------------------------------------------------------
class PushExecutor < A2A::Server::AgentExecutor
  STEPS    = 5
  STEP_SEC = 2.0

  def call(ctx)
    ctx.task.start!
    ctx.emit_status

    STEPS.times do |i|
      sleep STEP_SEC
      return if ctx.task.terminal?

      ctx.task.status = A2A::Models::TaskStatus.new(
        state:   A2A::Models::Types::TaskState::WORKING,
        message: "Step #{i + 1}/#{STEPS} complete"
      )
      ctx.emit_status
    end

    return if ctx.task.terminal?

    ctx.task.complete!(artifacts: [
      A2A::Models::Artifact.new(
        name:  "result",
        parts: [A2A::Models::Part.text("All #{STEPS} steps finished for task #{ctx.task.id[0, 8]}")]
      )
    ])
    ctx.emit_status
  end
end

# ---------------------------------------------------------------------------
# Agent card — push_notifications: true is required for the RPC methods
# to be accepted by the server.
# ---------------------------------------------------------------------------
card = A2A::Models::AgentCard.new(
  name:         "PushAgent",
  version:      "1.0",
  description:  "Demonstrates out-of-band push notification delivery",
  capabilities: A2A::Models::AgentCapabilities.new(
    streaming:          true,
    push_notifications: true
  ),
  skills: [
    A2A::Models::AgentSkill.new(
      name:        "push_demo",
      description: "Runs a 5-step task and pushes a status update after each step",
      tags:        ["push_demo"]
    )
  ],
  supported_interfaces: [
    A2A::Models::AgentInterface.new(url: "http://localhost:9292")
  ]
)

puts "Starting PushAgent on http://localhost:9292"
puts "  push_notifications: true"
puts "  #{PushExecutor::STEPS} steps × #{PushExecutor::STEP_SEC}s = ~#{(PushExecutor::STEPS * PushExecutor::STEP_SEC).to_i}s per task"
puts "Press Ctrl-C to stop."
puts

# PushSender refuses webhooks on private addresses unless told otherwise. This
# demo's webhook is on localhost; leave the option off in production.
A2A.server(
  agent_card:  card,
  executor:    PushExecutor.new,
  push_sender: A2A::Server::PushSender.new(allow_private_networks: true)
).run
