#!/usr/bin/env ruby
# frozen_string_literal: true

# Usage: bundle exec ruby examples/06_push_notifications/client.rb
#
# Start the server first:
#   bundle exec ruby examples/06_push_notifications/server.rb
#
# What this demo shows:
#   1. A local webhook receiver starts on port 9293 to capture push deliveries.
#   2. A task is submitted via SendMessage with return_immediately, so the
#      call comes back with the task ID while the agent is still working.
#   3. The client registers a webhook URL via CreateTaskPushNotificationConfig.
#   4. The server delivers an HTTP POST to the webhook after each step — no
#      open SSE connection required for the client to receive updates.
#   5. GetTaskPushNotificationConfig and list confirm the config is stored.
#   6. DeleteTaskPushNotificationConfig removes the config; list confirms it gone.

require_relative "../common_config"
require "webrick"
require "json"

A2A_URL      = "http://localhost:9292"
WEBHOOK_PORT = 9293
WEBHOOK_URL  = "http://localhost:#{WEBHOOK_PORT}/webhook"

def divider = puts("─" * 60)

# ---------------------------------------------------------------------------
# Webhook receiver — a minimal WEBrick server that captures every incoming
# POST and forwards the parsed payload to a Queue for the main thread.
# ---------------------------------------------------------------------------
webhook_queue  = Queue.new
webhook_server = WEBrick::HTTPServer.new(
  Port:      WEBHOOK_PORT,
  Logger:    WEBrick::Log.new(File::NULL),
  AccessLog: []
)
webhook_server.mount_proc "/webhook" do |req, res|
  payload = JSON.parse(req.body) rescue { "raw" => req.body }
  webhook_queue << payload
  res.status = 200
  res.body   = "ok"
end
webhook_thread = Thread.new { webhook_server.start }
at_exit { webhook_server.shutdown }

puts <<~HEREDOC

  === Webhook receiver listening on #{WEBHOOK_URL} ===

HEREDOC

# ---------------------------------------------------------------------------
# Confirm the server is up and supports push notifications
# ---------------------------------------------------------------------------
base_client = A2A.client(url: A2A_URL)
card        = base_client.agent_card

puts <<~HEREDOC
  === Agent Card ===
    Name:               #{card.name}
    Description:        #{card.description}
    push_notifications: #{card.capabilities&.push_notifications}
    streaming:          #{card.capabilities&.streaming}

HEREDOC
abort "Agent does not advertise push notification support." unless card.capabilities&.push_notifications
divider

# ---------------------------------------------------------------------------
# Submit the task. return_immediately: true hands back the task while the
# agent is still working, so no connection stays open.
# ---------------------------------------------------------------------------
puts
puts "Submitting task via SendMessage (return_immediately)…"

task = base_client.send_message(
  message:       A2A::Models::Message.user("run push demo"),
  configuration: A2A::Models::SendMessageConfiguration.new(return_immediately: true)
)
task_id = task.id

puts "  Task started: id=#{task_id[0, 8]} state=#{task.state}"
puts

# ---------------------------------------------------------------------------
# Register the webhook via CreateTaskPushNotificationConfig
# ---------------------------------------------------------------------------
puts "Registering webhook via CreateTaskPushNotificationConfig…"
config = base_client.create_push_config(
  task_id,
  A2A::Models::TaskPushNotificationConfig.new(url: WEBHOOK_URL)
)
puts "  Webhook registered: #{WEBHOOK_URL}"
puts

# ---------------------------------------------------------------------------
# Confirm storage via GetTaskPushNotificationConfig and list
# ---------------------------------------------------------------------------
stored  = base_client.get_push_config(task_id, config.id)
configs = base_client.list_push_configs(task_id)

puts "GetTaskPushNotificationConfig   → url=#{stored.url}"
puts "ListTaskPushNotificationConfigs → #{configs.length} config(s) registered"
divider

# ---------------------------------------------------------------------------
# Watch push deliveries arrive from the server.
# Each payload is a StreamResponse, the same envelope a stream carries. Stop
# when a status event reports a terminal state.
# ---------------------------------------------------------------------------
puts <<~HEREDOC

  Watching webhook for incoming push notifications…
  (the client has NO open SSE connection — all updates arrive out-of-band)

HEREDOC

received = []
loop do
  event = A2A::Models::StreamResponse.from_hash(webhook_queue.pop).payload

  case event
  when A2A::Models::TaskArtifactUpdateEvent
    puts "  push received → artifact=#{event.artifact.name}"

  when A2A::Models::TaskStatusUpdateEvent
    received << event
    line = "  push received → state=#{event.status.state}"
    line += " (#{event.status.message})" if event.status.message
    line += "  [FINAL]"                   if event.final?
    puts line
    break if event.final?
  end
end

puts
divider

# ---------------------------------------------------------------------------
# Delete the push config and confirm it is gone
# ---------------------------------------------------------------------------
puts
puts "Calling DeleteTaskPushNotificationConfig…"
base_client.delete_push_config(task_id, config.id)

list_after = base_client.list_push_configs(task_id)
puts "ListTaskPushNotificationConfigs → #{list_after.length} config(s) remaining"
puts

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
divider
puts <<~HEREDOC

  === Summary ===
    Push notifications received : #{received.length}
    States delivered            : #{received.map { |p| p.status.state }.join(" → ")}
    Final delivery seen         : #{received.any?(&:final?) ? 'yes' : 'no'}
    Config cleaned up           : #{list_after.empty? ? 'yes' : 'no'}

HEREDOC

# ---------------------------------------------------------------------------
# Verification
# ---------------------------------------------------------------------------
states     = received.map { |p| p.status.state }
last_state = states.last
push_ok    = received.length >= 2
final_ok   = received.last&.final?
state_ok   = last_state == A2A::Models::Types::TaskState::COMPLETED
cleanup_ok = list_after.empty?
all_ok     = push_ok && final_ok && state_ok && cleanup_ok
puts <<~HEREDOC
  === Verification ===
    Push notifications received (≥2) : #{push_ok    ? 'PASS' : 'FAIL'}
    Final push delivery seen         : #{final_ok   ? 'PASS' : 'FAIL'}
    Final state is completed         : #{state_ok   ? 'PASS' : 'FAIL'}
    Config deleted successfully      : #{cleanup_ok ? 'PASS' : 'FAIL'}

HEREDOC
puts(all_ok ? "All assertions passed." : "One or more assertions failed.")
