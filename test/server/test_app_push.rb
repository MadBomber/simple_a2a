# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestServerAppPush < Minitest::Test
  include AgentHelper

  HOOK = "https://example.com/hook"

  class RecordingSender
    attr_reader :deliveries

    def initialize = @deliveries = []
    def deliver(config, event) = @deliveries << [config, event]
    def events = @deliveries.map(&:last)
  end


  def setup
    @app = build_app(executor: executor { |ctx| ctx.task.start! })
    @id  = send_message(@app).dig("result", "task", "id")
  end


  def create(**extra)
    rpc(@app, "CreateTaskPushNotificationConfig",
        { "taskId" => @id, "url" => HOOK, **extra.transform_keys(&:to_s) })
  end


  def test_methods_need_the_capability
    app = build_app(card: build_card(capabilities: M::AgentCapabilities.new))
    %w[CreateTaskPushNotificationConfig GetTaskPushNotificationConfig ListTaskPushNotificationConfigs
       DeleteTaskPushNotificationConfig].each do |method|
      assert_equal Code::PUSH_NOT_SUPPORTED, rpc(app, method).dig("error", "code"), method
    end
    response = send_message(app, configuration: { "taskPushNotificationConfig" => { "url" => HOOK } })
    assert_equal Code::PUSH_NOT_SUPPORTED, response.dig("error", "code")
  end


  def test_create_assigns_an_id
    result = create(token: "t")["result"]
    refute_empty result["id"]
    assert_equal [@id, HOOK, "t"], result.values_at("taskId", "url", "token")
  end


  def test_create_errors
    { { "url" => HOOK } => Code::INVALID_PARAMS,
      { "taskId" => @id } => Code::INVALID_PARAMS,
      { "taskId" => "nope", "url" => HOOK } => Code::TASK_NOT_FOUND }.each do |params, code|
      response = rpc(@app, "CreateTaskPushNotificationConfig", params)
      assert_equal code, response.dig("error", "code"), params.inspect
    end
  end


  def test_get_list_and_delete
    a, b = [create(id: "a"), create(id: "b")].map { |response| response["result"] }
    get  = ->(id) { rpc(@app, "GetTaskPushNotificationConfig", { "taskId" => @id, "id" => id }) }
    list = -> { rpc(@app, "ListTaskPushNotificationConfigs", { "taskId" => @id }).dig("result", "configs") }

    assert_equal a, get.call("a")["result"]
    assert_equal [a, b], list.call
    2.times do
      response = rpc(@app, "DeleteTaskPushNotificationConfig", { "taskId" => @id, "id" => "a" })
      assert_equal({}, response["result"])
    end
    assert_equal [b], list.call
    assert_equal Code::TASK_NOT_FOUND, get.call("a").dig("error", "code")
    assert_equal Code::INVALID_PARAMS, get.call(nil).dig("error", "code")
  end


  def test_events_are_delivered_to_the_webhook_given_with_the_message
    sender = RecordingSender.new
    app    = build_app(push_sender: sender)
    send_message(app, configuration: { "taskPushNotificationConfig" => { "url" => HOOK } })
    assert_equal [M::TaskArtifactUpdateEvent, M::TaskStatusUpdateEvent], sender.events.map(&:class)
    assert_equal State::COMPLETED, sender.events.last.status.state
    assert_equal [HOOK], sender.deliveries.map { |config, _| config.url }.uniq
  end


  def test_a_0_3_webhook_gets_the_task
    sender = RecordingSender.new
    app    = build_app(push_sender: sender)
    rpc(app, "message/send",
        { "message" => { "role" => "user", "parts" => [{ "kind" => "text", "text" => "hi" }] },
          "configuration" => { "pushNotificationConfig" => { "url" => HOOK } } }, version: "0.3")
    assert_instance_of M::Task, sender.events.last
    assert_equal "0.3", sender.deliveries.last.first.protocol_version
  end


  def test_a_real_webhook_is_called_in_order
    received = []
    webhook  = lambda do |env|
      received << [env["HTTP_AUTHORIZATION"], env["CONTENT_TYPE"], JSON.parse(env["rack.input"].read)]
      [200, {}, []]
    end
    steps = executor do |ctx|
      ctx.task.start!
      ctx.emit_status
      ctx.task.complete!
      ctx.emit_status
    end
    with_server(webhook) do |hook_url|
      sender = A2A::Server::PushSender.new(allow_private_networks: true)
      with_server(build_app(executor: steps, push_sender: sender)) do |url|
        auth   = M::AuthenticationInfo.new(scheme: "Bearer", credentials: "s3")
        config = M::TaskPushNotificationConfig.new(url: "#{hook_url}/cb", authentication: auth)
        A2A.client(url: url).send_message(message: M::Message.user("go"),
                                          configuration: { "taskPushNotificationConfig" => config.to_h })
        wait_until { received.size == 2 }
      end
    end
    assert_equal ["Bearer s3"], received.map(&:first).uniq
    assert_equal ["application/a2a+json"], received.map { |call| call[1] }.uniq
    assert_equal([State::WORKING, State::COMPLETED],
                 received.map { |call| call.last.dig("statusUpdate", "status", "state") })
  end
end
