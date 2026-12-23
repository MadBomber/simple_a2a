# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestServerAppSSE < Minitest::Test
  include AgentHelper

  def stream(url, text = "go")
    [].tap do |events|
      A2A.sse_client(url: url).send_subscribe(message: M::Message.user(text)) { |event| events << event }
    end
  end


  def pausing_executor
    executor do |ctx|
      ctx.task.start!
      ctx.emit_status
      sleep 0.2
      ctx.emit_artifact(A2A::Models::Artifact.new(parts: [A2A::Models::Part.text("result")]),
                        last_chunk: true)
      ctx.task.complete!
      ctx.emit_status(final: true)
    end
  end


  def test_stream_starts_with_the_task_and_ends_with_the_final_status
    with_server(build_app(executor: pausing_executor)) do |url|
      events = stream(url)
      assert_equal [M::Task, M::TaskStatusUpdateEvent, M::TaskArtifactUpdateEvent, M::TaskStatusUpdateEvent],
                   events.map(&:class)
      assert_equal State::SUBMITTED, events.first.state
      assert_equal "result", events[2].artifact.parts.first.text
      assert events.last.final?
      assert_equal State::COMPLETED, events.last.status.state
    end
  end


  def test_frames_are_json_rpc_responses_with_the_request_id
    with_server(build_app) do |url|
      body = JSON.generate({ "jsonrpc" => "2.0", "id" => 42, "method" => "SendStreamingMessage",
                             "params" => { "message" => user_message } })
      internet = Async::HTTP::Internet.new
      text = internet.post(url, headers: { "a2a-version" => "1.0" }, body: body).read
      frames = text.split("\n\n").map { |frame| JSON.parse(frame.delete_prefix("data: ")) }
      assert_equal [42], frames.map { |frame| frame["id"] }.uniq
      assert_equal(%w[task artifactUpdate statusUpdate], frames.map { |frame| frame["result"].keys.first })
    ensure
      internet&.close
    end
  end


  def test_artifacts_not_emitted_are_sent_as_a_final_snapshot
    quiet = executor do |ctx|
      part = A2A::Models::Part.text("late")
      ctx.task.complete!(artifacts: [A2A::Models::Artifact.new(parts: [part])])
      ctx.emit_status
    end
    with_server(build_app(executor: quiet)) do |url|
      last = stream(url).last
      assert_instance_of M::Task, last
      assert_equal "late", last.artifacts.first.parts.first.text
    end
  end


  def test_executor_error_raises_in_the_client_and_fails_the_task
    broken = executor do |ctx|
      ctx.task.start!
      ctx.emit_status
      raise "executor blew up"
    end
    with_server(build_app(executor: broken)) do |url|
      events = []
      error  = assert_raises(A2A::Error) do
        A2A.sse_client(url: url).send_subscribe(message: M::Message.user("go")) { |event| events << event }
      end
      assert_equal "executor blew up", error.message
      assert_equal State::FAILED, events.last.status.state
      assert_equal State::FAILED, A2A.client(url: url).get_task(events.first.id).state
    end
  end


  def test_second_subscriber_gets_a_snapshot_then_the_same_events
    with_server(build_app(executor: pausing_executor)) do |url|
      first  = []
      second = []
      main   = Async do
        A2A.sse_client(url: url).send_subscribe(message: M::Message.user("go")) { |event| first << event }
      end
      wait_until { first.any?(M::TaskStatusUpdateEvent) }
      A2A.sse_client(url: url).resubscribe(task_id: first.first.id) { |event| second << event }
      main.wait

      assert_instance_of M::Task, second.first
      assert_equal first.first.id, second.first.id
      assert_equal first.last(2).map(&:to_h), second.last(2).map(&:to_h)
    end
  end


  def test_subscribing_to_a_waiting_task_gives_the_snapshot
    app = build_app(executor: executor { |ctx| ctx.task.require_input!(message: "Well?") })
    with_server(app) do |url|
      id     = A2A.client(url: url).send_message(message: M::Message.user("go")).id
      events = []
      A2A.sse_client(url: url).resubscribe(task_id: id) { |event| events << event }
      assert_equal [State::INPUT_REQUIRED], events.map(&:state)
    end
  end


  def test_subscribe_errors
    app = build_app
    id  = send_message(app).dig("result", "task", "id")
    { { "id" => id } => Code::UNSUPPORTED_OPERATION,
      { "id" => "nope" } => Code::TASK_NOT_FOUND,
      {} => Code::INVALID_PARAMS }.each do |params, code|
      assert_equal code, rpc(app, "SubscribeToTask", params).dig("error", "code"), params.inspect
    end
  end


  def test_cancel_ends_the_stream
    lingering = executor do |ctx|
      ctx.task.start!
      ctx.emit_status
      sleep 0.05 until ctx.task.terminal?
      sleep 0.3
    end
    with_server(build_app(executor: lingering)) do |url|
      events = []
      main   = Async do
        A2A.sse_client(url: url).send_subscribe(message: M::Message.user("go")) { |event| events << event }
      end
      wait_until { events.size == 2 }
      A2A.client(url: url).cancel_task(events.first.id)
      main.wait
      assert_equal State::CANCELED, events.last.status.state
    end
  end


  def test_task_outlives_a_client_that_hangs_up
    with_server(build_app(executor: pausing_executor)) do |url|
      id = nil
      A2A.sse_client(url: url).send_subscribe(message: M::Message.user("go")) do |event|
        id = event.id
        break
      end
      client = A2A.client(url: url)
      wait_until { client.get_task(id).terminal? }
      assert_equal State::COMPLETED, client.get_task(id).state
    end
  end


  def test_return_immediately
    with_server(build_app(executor: pausing_executor)) do |url|
      client = A2A.client(url: url)
      task   = client.send_message(message: M::Message.user("go"),
                                   configuration: M::SendMessageConfiguration.new(return_immediately: true))
      refute task.terminal?
      wait_until { client.get_task(task.id).terminal? }
      assert_equal State::COMPLETED, client.get_task(task.id).state
    end
  end
end
