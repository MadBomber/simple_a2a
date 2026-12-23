# frozen_string_literal: true

require "test_helper"
require "support/agent_helper"

class TestCompatV03 < Minitest::Test
  include AgentHelper

  Up    = A2A::Compat::V03::Upgrade
  Down  = A2A::Compat::V03::Downgrade
  Cards = A2A::Compat::V03::Card

  def test_parts_both_ways
    { { "kind" => "text", "text" => "x" } => { "text" => "x", "mediaType" => "text/plain" },
      { "kind" => "data",
        "data" => { "a" => 1 } } => { "data" => { "a" => 1 }, "mediaType" => "application/json" },
      { "kind" => "file", "metadata" => { "m" => 1 },
        "file" => { "bytes" => "eA==", "name" => "x.txt", "mimeType" => "text/csv" } } =>
        { "raw" => "eA==", "filename" => "x.txt", "mediaType" => "text/csv", "metadata" => { "m" => 1 } },
      { "kind" => "file", "file" => { "uri" => "http://x" } } => { "url" => "http://x" } }.each do |old, new|
      assert_equal new, Up.part(old)
      assert_equal old, Down.part(new)
    end
  end


  def test_data_that_is_not_an_object_is_wrapped
    assert_equal({ "value" => [1] }, Down.part({ "data" => [1] })["data"])
  end


  def test_every_state_both_ways
    A2A::Compat::V03::STATES.each do |old, new|
      assert_equal new, Up.status({ "state" => old })["state"]
      assert_equal old, Down.status({ "state" => new })["state"]
    end
    assert_equal State::ALL.sort, A2A::Compat::V03::STATES.values.sort
    assert_equal "unknown", Down.status({ "state" => "TASK_STATE_UNSPECIFIED" })["state"]
  end


  def test_task_round_trip
    task = M::Task.new(
      id: "t", context_id: "c", status: M::TaskStatus.new(state: State::INPUT_REQUIRED, message: "Well?"),
      artifacts: [M::Artifact.new(parts: [M::Part.json({ "a" => 1 })])], history: [M::Message.user("hi")]
    ).to_h
    assert_equal task, Up.task(Down.task(task))
  end


  def test_events_carry_their_kind
    status   = { "statusUpdate" => { "taskId" => "t", "status" => { "state" => State::INPUT_REQUIRED } } }
    artifact = { "artifactUpdate" => { "taskId" => "t", "artifact" => { "parts" => [] } } }
    message  = { "message" => { "role" => "ROLE_AGENT", "parts" => [] } }
    old      = [status, artifact, message].map { |hash| Down.response(hash) }
    assert_equal(%w[status-update artifact-update message], old.map { |hash| hash["kind"] })
    assert_equal true, old.first["final"]
    assert_equal([status, artifact, message], old.map { |hash| Up.response(hash) })
    assert_raises(A2A::InvalidAgentResponseError) { Down.response({ "other" => {} }) }
  end


  def test_configuration_both_ways
    old = { "blocking" => false, "historyLength" => 2,
            "pushNotificationConfig" => { "url" => "u", "authentication" => { "schemes" => ["Bearer"] } } }
    new = { "historyLength" => 2, "returnImmediately" => true,
            "taskPushNotificationConfig" => { "url" => "u", "authentication" => { "scheme" => "Bearer" } } }
    assert_equal new, Up.configuration(old)
    assert_equal old, Down.configuration(new)
    assert_equal({}, Up.configuration({ "blocking" => true }))
  end


  def test_input_is_not_modified
    old = { "message" => { "kind" => "message", "role" => "user",
                           "parts" => [{ "kind" => "text", "text" => "x" }] } }
    before = Marshal.load(Marshal.dump(old))
    Up.params("SendMessage", old)
    assert_equal before, old
  end


  def test_methods_without_an_equivalent
    assert_raises(A2A::UnsupportedOperationError) { Down.method_name("ListTasks") }
  end


  def secured_card
    build_card(
      security_schemes: { "key" => M::SecurityScheme.api_key(location: "header", name: "X-Key"),
                          "jwt" => M::SecurityScheme.http(scheme: "bearer", bearer_format: "JWT") },
      security_requirements: [{ "schemes" => { "jwt" => { "list" => ["read"] } } }]
    ).to_h
  end


  def test_card_downgrade_adds_the_old_fields
    card = Cards.downgrade(secured_card)
    assert_equal %w[0.3.0 http://localhost/a2a JSONRPC],
                 card.values_at("protocolVersion", "url", "preferredTransport")
    assert_equal [{ "jwt" => ["read"] }], card["security"]
    key = card.dig("securitySchemes", "key")
    assert_equal %w[apiKey header X-Key], key.values_at("type", "in", "name")
    assert_equal "X-Key", key.dig("apiKeySecurityScheme", "name")
  end


  def test_card_with_both_sets_of_fields_reads_as_the_new_one
    assert_equal secured_card, Cards.upgrade(Cards.downgrade(secured_card))
  end


  def test_card_from_a_0_3_server
    old = { "name" => "Old", "version" => "1", "protocolVersion" => "0.3.0", "url" => "http://old",
            "additionalInterfaces" => [{ "url" => "http://old/rest", "transport" => "HTTP+JSON" }],
            "supportsAuthenticatedExtendedCard" => true, "capabilities" => { "streaming" => true },
            "securitySchemes" => { "k" => { "type" => "apiKey", "in" => "query", "name" => "q" } },
            "security" => [{ "k" => [] }] }
    card = M::AgentCard.from_hash(Cards.upgrade(old))
    assert_equal(%w[http://old http://old/rest], card.supported_interfaces.map(&:url))
    assert_equal(%w[0.3 0.3], card.supported_interfaces.map(&:protocol_version))
    assert card.capabilities.streaming
    assert card.capabilities.extended_agent_card
    assert_equal "query", card.security_schemes["k"].details.location
    assert_equal [{ "schemes" => { "k" => { "list" => [] } } }], card.security_requirements
  end


  def test_card_without_interfaces
    refute Cards.downgrade(build_card(supported_interfaces: []).to_h).key?("url")
  end
end
