# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestClientBase < Minitest::Test
  include AgentHelper

  # Answers every call with the given result and records what was sent.
  def client_returning(result = nil, error: nil, **)
    client = A2A::Client::Base.new(url: "http://localhost:9292", **)
    @sent  = sent = []
    client.define_singleton_method(:http_post) do |body|
      sent << JSON.parse(body)
      JSON.generate({ "jsonrpc" => "2.0", "id" => "1", "result" => result, "error" => error }.compact)
    end
    client
  end


  def task_hash = { "id" => "t", "contextId" => "c", "status" => { "state" => State::COMPLETED } }


  def test_send_message_returns_a_task_or_a_message
    task    = client_returning({ "task" => task_hash }).send_message(message: M::Message.user("hi"))
    message = client_returning({ "message" => user_message("yo") }).send_task(message: user_message)
    assert_instance_of M::Task, task
    assert_equal "yo", message.text_content
    assert_raises(A2A::InvalidAgentResponseError) { client_returning({}).send_message(message: user_message) }
  end


  def test_ids_go_into_the_message
    message = M::Message.user("hi")
    client_returning({ "task" => task_hash })
      .send_message(message: message, task_id: "t", context_id: "c", metadata: { "m" => 1 },
                    configuration: M::SendMessageConfiguration.new(history_length: 2))
    assert_equal "SendMessage", @sent.first["method"]
    params = @sent.first["params"]
    assert_equal %w[t c], params["message"].values_at("taskId", "contextId")
    assert_equal 2, params.dig("configuration", "historyLength")
    assert_equal({ "m" => 1 }, params["metadata"])
    assert_nil message.task_id
  end


  def test_errors_raise_the_matching_class
    { -32_001 => A2A::TaskNotFoundError, -32_009 => A2A::VersionNotSupportedError,
      -32_602 => A2A::JsonRpc::InvalidParamsError, -32_603 => A2A::Error,
      5 => A2A::Error }.each do |code, klass|
      error = assert_raises(A2A::Error) do
        client_returning(error: { "code" => code, "message" => "no" }).get_task("t")
      end
      assert_instance_of klass, error
      assert_equal "no", error.message
    end
  end


  def test_list_tasks
    page = { "tasks" => [task_hash], "nextPageToken" => "n", "pageSize" => 1, "totalSize" => 2 }
    list = client_returning(page)
           .list_tasks(page_size: 1, status_timestamp_after: Time.utc(2026))
    assert_equal ["t"], list.map(&:id)
    assert_equal [1, 1, 2], [list.size, list.page_size, list.total_size]
    assert list.more?
    refute list.empty?
    assert_equal({ "pageSize" => 1, "statusTimestampAfter" => "2026-01-01T00:00:00.000Z" },
                 @sent.first["params"])
  end


  def test_headers
    client = A2A::Client::Base.new(url: "http://x", extensions: %w[a b],
                                   headers: { authorization: "Bearer t" })
    assert_equal({ "content-type" => "application/json", "a2a-version" => "1.0", "a2a-extensions" => "a,b",
                   "authorization" => "Bearer t" }, client.send(:rpc_headers))
    assert_raises(A2A::VersionNotSupportedError) { A2A::Client::Base.new(url: "http://x", protocol_version: "0.2") }
  end


  def test_speaking_v03
    old    = { "kind" => "task", "id" => "t", "status" => { "state" => "input-required" } }
    client = client_returning(old, protocol_version: "0.3")
    assert_equal State::INPUT_REQUIRED, client.send_message(message: M::Message.user("hi")).state
    assert_equal "message/send", @sent.last["method"]
    assert_equal "user", @sent.last.dig("params", "message", "role")
    assert_equal State::INPUT_REQUIRED, client.get_task("t").state
    assert_equal "tasks/get", @sent.last["method"]
    assert_raises(A2A::UnsupportedOperationError) { client.list_tasks }
  end


  def test_everything_against_a_live_server
    capable = build_card(capabilities: M::AgentCapabilities.new(push_notifications: true,
                                                                extended_agent_card: true))
    asking  = executor { |ctx| ctx.task.require_input!(message: "Well?") }
    app     = build_app(card: capable, executor: asking, extended_agent_card: build_card(name: "Extended"))
    with_server(app) do |url|
      %w[1.0 0.3].each do |version|
        client = A2A.client(url: url, protocol_version: version)
        assert_equal "TestAgent", client.agent_card.name
        assert_equal "Extended", client.extended_agent_card.name

        task   = client.send_message(message: M::Message.user("hi"))
        config = client.create_push_config(task.id, M::TaskPushNotificationConfig.new(url: "https://example.com"))
        assert_equal config, client.get_push_config(task.id, config.id)
        assert_equal [config], client.list_push_configs(task.id)
        assert_nil client.delete_push_config(task.id, config.id)
        assert_empty client.list_push_configs(task.id)
        assert_equal State::CANCELED, client.cancel_task(task.id).state
      end
      assert_equal 2, A2A.client(url: url).list_tasks.size
    end
  end
end
