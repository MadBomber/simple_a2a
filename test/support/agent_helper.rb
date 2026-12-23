# frozen_string_literal: true

require "async"
require "async/http/endpoint"
require "async/http/internet"
require "falcon"
require "rack/mock"
require "socket"

# Builds agents and talks to them, in process or over HTTP.
module AgentHelper
  M     = A2A::Models
  State = M::Types::TaskState
  Code  = A2A::JsonRpc::ErrorCode

  def build_card(name: "TestAgent", **attributes)
    M::AgentCard.new(
      name: name,
      description: "An agent for tests",
      version: "2.5",
      capabilities: M::AgentCapabilities.new(streaming: true, push_notifications: true),
      skills: [M::AgentSkill.new(name: "echo", description: "Echoes", tags: ["test"])],
      supported_interfaces: [M::AgentInterface.new(url: "http://localhost/a2a")],
      **attributes
    )
  end


  # The block is the executor's #call.
  def executor(&)
    Class.new(A2A::Server::AgentExecutor) { define_method(:call, &) }.new
  end


  def echo_executor
    executor do |ctx|
      part = A2A::Models::Part.text("echo: #{ctx.message.text_content}")
      ctx.task.complete!(artifacts: [A2A::Models::Artifact.new(name: "reply", parts: [part])])
    end
  end


  def build_app(executor: echo_executor, card: build_card, **)
    A2A::Server::App.build(agent_card: card, executor: executor, **)
  end


  def rpc(app, method, params = {}, version: "1.0", headers: {})
    body = JSON.generate({ "jsonrpc" => "2.0", "id" => 7, "method" => method, "params" => params })
    env  = { :input => body, "CONTENT_TYPE" => "application/json" }
    env["HTTP_A2A_VERSION"] = version if version
    JSON.parse(Rack::MockRequest.new(app).post("/", env.merge(headers)).body)
  end


  def user_message(text = "hello", **ids)
    M::Message.new(role: M::Types::Role::USER, parts: [M::Part.text(text)], **ids).to_h
  end


  def send_message(app, text = "hello", configuration: nil, **ids)
    params = { "message" => user_message(text, **ids), "configuration" => configuration }.compact
    rpc(app, "SendMessage", params)
  end


  # Runs the block with the URL of a live Falcon server for the app.
  def with_server(app)
    port = TCPServer.open("localhost", 0) { |socket| socket.addr[1] }
    url  = "http://localhost:#{port}"

    Async do |task|
      endpoint    = Async::HTTP::Endpoint.parse(url)
      server      = Falcon::Server.new(A2A::Server::FalconRunner.middleware(app), endpoint)
      server_task = task.async { server.run }
      wait_until { port_open?(port) }
      yield url
    ensure
      server_task&.stop
    end.wait
  end


  def port_open?(port)
    TCPSocket.new("localhost", port).close
    true
  rescue SystemCallError
    false
  end


  def wait_until(seconds: 5)
    deadline = Time.now + seconds
    until yield
      raise "condition not met within #{seconds}s" if Time.now > deadline

      sleep 0.01
    end
  end
end
