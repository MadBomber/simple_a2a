# frozen_string_literal: true

require "test_helper"
require "net/http"
require "zlib"
require "support/agent_helper"

class TestServerApp < Minitest::Test
  include AgentHelper

  def error_code(response) = response.dig("error", "code")


  def asking_executor
    executor do |ctx|
      if ctx.is_a?(A2A::Server::ResumeContext)
        part = A2A::Models::Part.text("You said: #{ctx.resume_message.text_content}")
        ctx.task.complete!(artifacts: [A2A::Models::Artifact.new(parts: [part])])
      else
        ctx.task.require_input!(message: "What is your name?")
      end
    end
  end

  # --- SendMessage ---

  def test_send_message_wraps_the_task
    response = send_message(build_app)
    assert_equal 7, response["id"]
    assert_equal ["task"], response["result"].keys
    task = response.dig("result", "task")
    assert_equal State::COMPLETED, task.dig("status", "state")
    assert_equal "echo: hello", task.dig("artifacts", 0, "parts", 0, "text")
  end


  def test_send_message_records_the_message_in_history
    task    = send_message(build_app).dig("result", "task")
    message = task["history"].first
    assert_equal task["id"], message["taskId"]
    assert_equal task["contextId"], message["contextId"]
    assert_equal "ROLE_USER", message["role"]
  end


  def test_send_message_keeps_the_clients_context
    task = send_message(build_app, context_id: "ctx-9").dig("result", "task")
    assert_equal "ctx-9", task["contextId"]
  end


  def test_send_message_validates_the_message
    app = build_app
    bad = {
      {} => "message",
      { "message" => "hi" } => "message",
      { "message" => { "role" => "user", "parts" => [{ "text" => "x" }] } } => "message.role",
      { "message" => { "role" => "ROLE_USER", "parts" => [] } } => "message.parts",
      { "message" => { "role" => "ROLE_USER", "parts" => "x" } } => "message.parts",
      { "message" => { "role" => "ROLE_USER",
                       "parts" => [{ "text" => "x", "url" => "y" }] } } => "message.parts",
      { "message" => user_message, "configuration" => 5 } => "configuration",
      { "message" => user_message, "configuration" => { "historyLength" => -1 } } => "historyLength"
    }
    bad.each do |params, field|
      response = rpc(app, "SendMessage", params)
      assert_equal Code::INVALID_PARAMS, error_code(response), params.inspect
      detail = response.dig("error", "data", 0)
      assert_equal "type.googleapis.com/google.rpc.BadRequest", detail["@type"]
      assert_equal field, detail.dig("fieldViolations", 0, "field")
    end
  end


  def test_params_must_be_an_object
    assert_equal Code::INVALID_PARAMS, error_code(rpc(build_app, "GetTask", ["x"]))
  end


  def test_history_length_limits_the_history
    app     = build_app(executor: asking_executor)
    first   = send_message(app, "one").dig("result", "task")
    configs = { "historyLength" => 1 }
    second  = send_message(app, "two", configuration: configs, task_id: first["id"]).dig("result", "task")
    assert_equal(["two"], second["history"].map { |m| m.dig("parts", 0, "text") })

    all  = rpc(app, "GetTask", { "id" => first["id"] })["result"]
    none = rpc(app, "GetTask", { "id" => first["id"], "historyLength" => 0 })["result"]
    assert_equal 2, all["history"].size
    refute none.key?("history")
  end

  # --- continuing a task ---

  def test_a_message_with_a_task_id_resumes_the_task
    app   = build_app(executor: asking_executor)
    first = send_message(app).dig("result", "task")
    assert_equal State::INPUT_REQUIRED, first.dig("status", "state")
    assert_equal "What is your name?", first.dig("status", "message", "parts", 0, "text")

    second = send_message(app, "Alice", task_id: first["id"]).dig("result", "task")
    assert_equal first["id"], second["id"]
    assert_equal first["contextId"], second["contextId"]
    assert_equal State::COMPLETED, second.dig("status", "state")
    assert_equal "You said: Alice", second.dig("artifacts", 0, "parts", 0, "text")
  end


  def test_continuing_an_unknown_task_is_not_found
    response = send_message(build_app, task_id: "nope")
    assert_equal Code::TASK_NOT_FOUND, error_code(response)
    detail = response.dig("error", "data", 0)
    assert_equal "TASK_NOT_FOUND", detail["reason"]
    assert_equal "a2a-protocol.org", detail["domain"]
    assert_equal "nope", detail.dig("metadata", "taskId")
  end


  def test_continuing_a_finished_task_is_unsupported
    app = build_app
    id  = send_message(app).dig("result", "task", "id")
    assert_equal Code::UNSUPPORTED_OPERATION, error_code(send_message(app, task_id: id))
  end


  def test_continuing_with_another_context_is_rejected
    app = build_app(executor: asking_executor)
    id  = send_message(app).dig("result", "task", "id")
    assert_equal Code::INVALID_PARAMS, error_code(send_message(app, task_id: id, context_id: "other"))
  end


  def test_continuing_a_running_task_is_unsupported
    registry = A2A::Server::BroadcastRegistry.new
    app      = build_app(executor: asking_executor, broadcast_registry: registry)
    id       = send_message(app).dig("result", "task", "id")
    registry.register(id, A2A::Server::TaskBroadcast.new)
    assert_equal Code::UNSUPPORTED_OPERATION, error_code(send_message(app, task_id: id))
  end

  # --- GetTask / ListTasks / CancelTask ---

  def test_get_task
    app = build_app
    id  = send_message(app).dig("result", "task", "id")
    assert_equal id, rpc(app, "GetTask", { "id" => id }).dig("result", "id")
    assert_equal Code::TASK_NOT_FOUND, error_code(rpc(app, "GetTask", { "id" => "nope" }))
    assert_equal Code::INVALID_PARAMS, error_code(rpc(app, "GetTask"))
  end


  def test_list_tasks
    app = build_app
    2.times { send_message(app) }
    result = rpc(app, "ListTasks")["result"]
    assert_equal 2, result["tasks"].size
    assert_equal 2, result["totalSize"]
    assert_equal "", result["nextPageToken"]
    refute result["tasks"].first.key?("artifacts")
  end


  def test_cancel_task
    app = build_app(executor: executor { |ctx| ctx.task.start! })
    id  = send_message(app).dig("result", "task", "id")
    assert_equal State::CANCELED, rpc(app, "CancelTask", { "id" => id }).dig("result", "status", "state")
    assert_equal Code::TASK_NOT_CANCELABLE, error_code(rpc(app, "CancelTask", { "id" => id }))
    assert_equal Code::TASK_NOT_FOUND, error_code(rpc(app, "CancelTask", { "id" => "nope" }))
    assert_equal Code::INVALID_PARAMS, error_code(rpc(app, "CancelTask"))
  end

  # --- errors ---

  def test_executor_error_is_internal_and_fails_the_task
    storage  = A2A::Storage::Memory.new
    app      = build_app(executor: executor { |_ctx| raise "something went wrong" }, storage: storage)
    response = send_message(app)
    assert_equal Code::INTERNAL_ERROR, error_code(response)
    assert_equal State::FAILED, storage.list.first.state
    assert_equal "something went wrong", storage.list.first.status.message.text_content
  end


  def test_unknown_method
    assert_equal Code::METHOD_NOT_FOUND, error_code(rpc(build_app, "tasks/send"))
  end


  def test_unparsable_requests
    request = Rack::MockRequest.new(build_app)
    codes   = ["not json", '{"id":1,"method":"GetTask"}'].map do |body|
      JSON.parse(request.post("/", input: body).body).dig("error", "code")
    end
    assert_equal [Code::PARSE_ERROR, Code::INVALID_REQUEST], codes
  end

  # --- versions ---

  def test_unsupported_version
    response = rpc(build_app, "ListTasks", version: "0.5")
    assert_equal Code::VERSION_NOT_SUPPORTED, error_code(response)
    assert_equal 7, response["id"]
    assert_equal "1.0,0.3", response.dig("error", "data", 0, "metadata", "supportedVersions")
  end


  def test_patch_version_is_ignored
    assert_nil rpc(build_app, "ListTasks", version: "1.0.1")["error"]
  end


  def test_version_as_query_parameter
    body = JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "ListTasks" })
    json = Rack::MockRequest.new(build_app).post("/?A2A-Version=1.0", input: body).body
    assert_nil JSON.parse(json)["error"]
  end


  def test_no_version_means_v03
    response = rpc(build_app, "ListTasks", version: nil)
    assert_equal Code::METHOD_NOT_FOUND, error_code(response)
    assert_includes response.dig("error", "message"), "A2A-Version"
  end

  # --- capabilities ---

  def test_streaming_must_be_declared
    app = build_app(card: build_card(capabilities: M::AgentCapabilities.new))
    %w[SendStreamingMessage SubscribeToTask].each do |method|
      response = rpc(app, method, { "message" => user_message, "id" => "x" })
      assert_equal Code::UNSUPPORTED_OPERATION, error_code(response), method
    end
  end


  def test_required_extension_must_be_declared_by_the_client
    extension = M::AgentExtension.new(uri: "https://example.com/ext", required: true)
    optional  = M::AgentExtension.new(uri: "https://example.com/other")
    app = build_app(card: build_card(capabilities: M::AgentCapabilities.new(extensions: [extension,
                                                                                         optional])))
    assert_equal Code::EXTENSION_REQUIRED, error_code(rpc(app, "ListTasks"))

    headers = { "HTTP_A2A_EXTENSIONS" => "https://example.com/a, https://example.com/ext" }
    assert_nil rpc(app, "ListTasks", headers: headers)["error"]
  end

  # --- agent card ---

  def get_card(app, path: "/.well-known/agent-card.json", **)
    Rack::MockRequest.new(app).get(path, **)
  end


  def test_agent_card_is_pure_1_0_when_asked
    response = get_card(build_app, "HTTP_A2A_VERSION" => "1.0")
    card     = JSON.parse(response.body)
    assert_equal "application/json", response["Content-Type"]
    assert_equal "JSONRPC", card.dig("supportedInterfaces", 0, "protocolBinding")
    assert_equal ["text/plain"], card["defaultInputModes"]
    refute card.key?("url")
  end


  def test_agent_card_without_a_version_suits_both
    [get_card(build_app), get_card(build_app, path: "/agentCard")].each do |response|
      card = JSON.parse(response.body)
      assert_equal "http://localhost/a2a", card["url"]
      assert_equal "http://localhost/a2a", card.dig("supportedInterfaces", 0, "url")
    end
  end


  def test_agent_card_with_an_unsupported_version
    assert_equal 400, get_card(build_app, "HTTP_A2A_VERSION" => "9.9").status
  end


  def test_agent_card_caching
    app      = build_app
    response = get_card(app)
    assert_match(/max-age=\d+/, response["Cache-Control"])
    assert_equal "A2A-Version", response["Vary"]

    again = get_card(app, "HTTP_IF_NONE_MATCH" => response["ETag"])
    assert_equal 304, again.status
    assert_empty again.body
    refute_equal response["ETag"], get_card(app, "HTTP_A2A_VERSION" => "1.0")["ETag"]
  end


  def test_compressed_and_plain_clients_can_share_a_card
    with_server(build_app) do |url|
      uri    = URI("#{url}/.well-known/agent-card.json")
      bodies = ["identity", "gzip, deflate", "gzip, deflate"].map do |encoding|
        response = Net::HTTP.get_response(uri, { "Accept-Encoding" => encoding })
        gzipped  = response["Content-Encoding"] == "gzip"
        gzipped ? Zlib.gunzip(response.body) : response.body
      end
      assert_equal 1, bodies.uniq.size
    end
  end


  def test_extended_card
    capable = build_card(capabilities: M::AgentCapabilities.new(extended_agent_card: true))
    extended = build_card(name: "Extended")
    by_user  = ->(env) { build_card(name: "For #{env["HTTP_X_USER"]}") }
    method   = "GetExtendedAgentCard"

    assert_equal Code::UNSUPPORTED_OPERATION, error_code(rpc(build_app, method))
    assert_equal Code::EXTENDED_CARD_NOT_CONFIGURED, error_code(rpc(build_app(card: capable), method))

    app = build_app(card: capable, extended_agent_card: extended)
    assert_equal "Extended", rpc(app, method).dig("result", "name")

    app = build_app(card: capable, extended_agent_card: by_user)
    assert_equal "For ann", rpc(app, method, headers: { "HTTP_X_USER" => "ann" }).dig("result", "name")
  end
end
