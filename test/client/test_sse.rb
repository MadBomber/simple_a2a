# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestClientSSE < Minitest::Test
  include AgentHelper

  def setup
    @client = A2A::Client::SSE.new(url: "http://localhost:9292")
  end


  def status_frame(state, newline: "\n")
    event = { "taskId" => "t-1", "contextId" => "c-1", "status" => { "state" => state } }
    "data: #{JSON.generate({ "result" => { "statusUpdate" => event } })}#{newline * 2}"
  end


  def parse(text, chunk_size: 7)
    response = Struct.new(:body).new(text.scan(/.{1,#{chunk_size}}/m))
    [].tap { |events| @client.send(:parse_sse_stream, response) { |event| events << event } }
  end


  def test_events_survive_chunking_and_line_endings
    [["\n", 5], ["\r\n", 5], ["\r\n", 500]].each do |newline, chunk_size|
      text   = [State::WORKING, State::COMPLETED].map { |state| status_frame(state, newline: newline) }.join
      events = parse(text, chunk_size: chunk_size)
      assert_equal([State::WORKING, State::COMPLETED], events.map { |event| event.status.state })
    end
  end


  def test_every_kind_of_event_is_unwrapped
    { "task" => M::Task, "message" => M::Message, "statusUpdate" => M::TaskStatusUpdateEvent,
      "artifactUpdate" => M::TaskArtifactUpdateEvent }.each do |member, klass|
      assert_instance_of klass, parse("data: #{JSON.generate({ "result" => { member => {} } })}\n\n").first
    end
  end


  def test_comments_bad_json_and_unknown_members_are_skipped
    text = ": keep-alive\n\ndata: bad-json\n\nevent: ping\n\n" \
           "data: {\"result\":{\"new\":{}}}\n\n"
    assert_empty parse(text)
    assert_equal 1, parse(": note\n#{status_frame(State::WORKING)}").size
  end


  def test_error_event_raises
    error = assert_raises(A2A::TaskNotFoundError) do
      parse("data: {\"error\":{\"code\":-32001,\"message\":\"gone\"}}\n\n")
    end
    assert_equal "gone", error.message
  end


  def test_refused_stream_raises
    app = build_app(card: build_card(capabilities: M::AgentCapabilities.new))
    with_server(app) do |url|
      assert_raises(A2A::UnsupportedOperationError) do
        A2A.sse_client(url: url).send_subscribe(message: M::Message.user("hi")) { flunk }
      end
    end
    assert_raises(A2A::InvalidAgentResponseError) { @client.send(:reject_response, "<html>") }
    assert_raises(A2A::InvalidAgentResponseError) { @client.send(:reject_response, "{}") }
  end
end
