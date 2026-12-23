# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestPushSender < Minitest::Test
  include AgentHelper

  def setup
    @sender = A2A::Server::PushSender.new
    status  = M::TaskStatus.new(state: State::COMPLETED)
    @event  = M::TaskStatusUpdateEvent.new(task_id: "t-1", context_id: "c-1", status: status)
    @task   = M::Task.new(id: "t-1", status: status)
  end


  def config(url: "https://example.com/hook", version: nil, **)
    M::TaskPushNotificationConfig.new(url: url, **).tap { |value| value.protocol_version = version }
  end


  def headers(config, sender: @sender) = sender.send(:build_headers, config, "{}")


  def auth(scheme, credentials = nil) = M::AuthenticationInfo.new(scheme: scheme, credentials: credentials)


  def test_deliver_is_false_without_a_usable_config
    [nil, "text", config(url: ""), config(url: "ftp://example.com"), config(url: "::")].each do |value|
      assert_equal false, @sender.deliver(value, @event)
    end
  end


  def test_deliver_is_false_on_a_connection_error
    sender = A2A::Server::PushSender.new(allow_private_networks: true)
    assert_equal false, sender.deliver(config(url: "http://localhost:1"), @event)
  end


  def test_payload_is_a_stream_response
    payload = JSON.parse(@sender.send(:build_payload, config, @event))
    assert_equal "t-1", payload.dig("statusUpdate", "taskId")
  end


  def test_0_3_payload_is_a_bare_task
    payload = JSON.parse(@sender.send(:build_payload, config(version: "0.3"), @task))
    assert_equal %w[task completed], [payload["kind"], payload.dig("status", "state")]
    assert_equal "application/json", headers(config(version: "0.3"))["Content-Type"]
  end


  def test_headers
    assert_equal({ "Content-Type" => "application/a2a+json" }, headers(config))
    assert_equal "tok", headers(config(token: "tok"))["X-A2A-Notification-Token"]
    assert_equal "Basic abc", headers(config(authentication: auth("Basic", "abc")))["Authorization"]
  end


  def test_bearer_without_credentials_is_signed_with_the_servers_key
    key    = OpenSSL::PKey::RSA.new(2048)
    sender = A2A::Server::PushSender.new(private_key: key, key_id: "k1", issuer: "me")
    value  = headers(config(authentication: auth("Bearer")), sender: sender)["Authorization"]
    claims, header = JWT.decode(value.delete_prefix("Bearer "), key.public_key, true, algorithm: "RS256")
    assert_equal "me", claims["iss"]
    assert_equal Digest::SHA256.hexdigest("{}"), claims["payload_hash"]
    assert_equal "k1", header["kid"]
  end


  def test_a_scheme_without_credentials_is_never_sent_unauthenticated
    assert_raises(A2A::ConfigurationError) { headers(config(authentication: auth("Bearer"))) }
  end


  def test_private_addresses
    %w[127.0.0.1 10.1.2.3 172.16.0.1 192.168.1.1 169.254.169.254 0.0.0.0 100.64.0.1
       ::1 :: fe80::1%lo0 fd00::1 ::ffff:127.0.0.1].each do |address|
      assert @sender.send(:private_address?, address), address
    end
    %w[93.184.216.34 2606:2800:220:1::1].each do |address|
      refute @sender.send(:private_address?, address), address
    end
  end


  def test_private_webhooks_are_refused_unless_allowed
    calls = 0
    with_server(->(_env) { (calls += 1) && [204, {}, []] }) do |url|
      assert_equal false, @sender.deliver(config(url: url), @event)
      assert_equal 0, calls
      assert_equal true,
                   A2A::Server::PushSender.new(allow_private_networks: true).deliver(config(url: url),
                                                                                     @event)
      assert_equal 1, calls
    end
  end
end
