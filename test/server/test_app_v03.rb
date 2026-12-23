# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

# What a 0.3 client sees.
class TestServerAppV03 < Minitest::Test
  include AgentHelper

  def rpc3(app, method, params = {}) = rpc(app, method, params, version: nil)


  def message3(**extra)
    { "kind" => "message", "messageId" => "m1", "role" => "user",
      "parts" => [{ "kind" => "text", "text" => "hi" }] }.merge(extra.transform_keys(&:to_s))
  end


  def test_message_send_returns_a_bare_task
    result = rpc3(build_app, "message/send", { "message" => message3 })["result"]
    assert_equal "task", result["kind"]
    assert_equal "completed", result.dig("status", "state")
    assert_equal({ "kind" => "text", "text" => "echo: hi" }, result.dig("artifacts", 0, "parts", 0))
    assert_equal "user", result.dig("history", 0, "role")
  end


  def test_multi_turn
    app   = build_app(executor: executor { |ctx| ctx.task.require_input!(message: "More?") })
    first = rpc3(app, "message/send", { "message" => message3 })["result"]
    assert_equal "input-required", first.dig("status", "state")
    assert_equal "agent", first.dig("status", "message", "role")

    second = rpc3(app, "message/send", { "message" => message3(taskId: first["id"]) })["result"]
    assert_equal first["id"], second["id"]
    assert_equal 2, second["history"].size
  end


  def test_get_and_cancel
    app = build_app(executor: executor { |ctx| ctx.task.start! })
    id  = rpc3(app, "message/send", { "message" => message3 }).dig("result", "id")
    assert_equal "working", rpc3(app, "tasks/get", { "id" => id }).dig("result", "status", "state")
    assert_equal "canceled", rpc3(app, "tasks/cancel", { "id" => id }).dig("result", "status", "state")
  end


  def test_push_config_methods
    app    = build_app
    id     = rpc3(app, "message/send", { "message" => message3 }).dig("result", "id")
    config = { "url" => "https://example.com/hook",
               "authentication" => { "schemes" => ["Bearer"], "credentials" => "s3" } }
    prefix = "tasks/pushNotificationConfig"

    set = rpc3(app, "#{prefix}/set", { "taskId" => id, "pushNotificationConfig" => config })["result"]
    assert_equal id, set["taskId"]
    assert_equal ["Bearer"], set.dig("pushNotificationConfig", "authentication", "schemes")

    assert_equal set, rpc3(app, "#{prefix}/get", { "id" => id })["result"]
    assert_equal [set], rpc3(app, "#{prefix}/list", { "id" => id })["result"]

    params   = { "id" => id, "pushNotificationConfigId" => set.dig("pushNotificationConfig", "id") }
    response = rpc3(app, "#{prefix}/delete", params)
    assert response.key?("result")
    assert_nil response["result"]
    assert_empty rpc3(app, "#{prefix}/list", { "id" => id })["result"]
  end


  def test_extended_card
    capable = build_card(capabilities: M::AgentCapabilities.new(extended_agent_card: true))
    app     = build_app(card: capable, extended_agent_card: capable)
    result  = rpc3(app, "agent/getAuthenticatedExtendedCard")["result"]
    assert result["supportsAuthenticatedExtendedCard"]
  end


  def test_malformed_params_are_invalid
    response = rpc3(build_app, "message/send", { "message" => message3(parts: "text") })
    assert_equal Code::INVALID_PARAMS, response.dig("error", "code")
  end


  def test_streaming
    app = build_app(executor: executor { |ctx| ctx.task.complete! })
    with_server(app) do |url|
      events = []
      client = A2A.sse_client(url: url, protocol_version: "0.3")
      client.send_subscribe(message: M::Message.user("go")) { |event| events << event }
      assert_equal [M::Task, M::TaskStatusUpdateEvent], events.map(&:class)
      assert_equal State::COMPLETED, events.last.status.state
    end
  end
end
