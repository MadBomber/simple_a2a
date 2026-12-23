# frozen_string_literal: true

require "test_helper"

class TestAgentCard < Minitest::Test
  def minimal_card
    A2A::Models::AgentCard.new(
      name: "TestAgent",
      description: "Tests",
      version: "1.0",
      capabilities: A2A::Models::AgentCapabilities.new,
      skills: [
        A2A::Models::AgentSkill.new(name: "Ask Me!", description: "Asks", tags: ["qa"])
      ],
      supported_interfaces: [
        A2A::Models::AgentInterface.new(protocol_binding: "JSONRPC", url: "https://example.com/a2a",
                                        protocol_version: "1.0")
      ]
    )
  end


  def test_valid_minimal_card
    assert minimal_card.valid?
  end


  def test_invalid_without_name
    card = minimal_card
    card.name = nil
    refute card.valid?
  end


  def test_invalid_without_version
    card = minimal_card
    card.version = nil
    refute card.valid?
  end


  def test_invalid_without_capabilities
    card = minimal_card
    card.capabilities = nil
    refute card.valid?
  end


  def test_capabilities_defaults
    caps = A2A::Models::AgentCapabilities.new
    refute caps.streaming
    refute caps.push_notifications
    refute caps.extended_agent_card
  end


  def test_capabilities_custom
    caps = A2A::Models::AgentCapabilities.new(streaming: true, push_notifications: true)
    assert caps.streaming
    assert caps.push_notifications
    refute caps.extended_agent_card
  end


  def test_agent_provider
    prov = A2A::Models::AgentProvider.new(organization: "Acme Corp", url: "https://acme.example.com")
    assert prov.valid?
    assert_equal "Acme Corp", prov.organization
  end


  def test_agent_provider_requires_organization
    prov = A2A::Models::AgentProvider.new(organization: nil, url: "https://x")
    refute prov.valid?
  end


  def test_agent_skill_requires_name
    skill = A2A::Models::AgentSkill.new(name: nil)
    refute skill.valid?
  end


  def test_agent_interface_requires_all_fields
    iface = A2A::Models::AgentInterface.new(protocol_binding: "JSONRPC", url: nil, protocol_version: "1.0")
    refute iface.valid?
  end


  def test_to_h_roundtrip
    card = minimal_card
    h = card.to_h
    card2 = A2A::Models::AgentCard.from_hash(h)
    assert_equal "TestAgent", card2.name
    assert_equal "1.0", card2.version
    assert_instance_of A2A::Models::AgentCapabilities, card2.capabilities
    assert_equal 1, card2.skills.length
    assert_equal "Ask Me!", card2.skills.first.name
    assert_equal 1, card2.supported_interfaces.length
    assert_equal "https://example.com/a2a", card2.supported_interfaces.first.url
  end


  def test_from_hash_camel_case
    h = {
      "name" => "MyAgent",
      "version" => "2.0",
      "capabilities" => { "streaming" => true, "pushNotifications" => false, "extendedAgentCard" => false },
      "skills" => [{ "name" => "compute" }],
      "supportedInterfaces" => [{ "protocolBinding" => "JSONRPC", "url" => "https://api.example.com",
                                  "protocolVersion" => "1.0" }]
    }
    card = A2A::Models::AgentCard.from_hash(h)
    assert_equal "MyAgent", card.name
    assert card.capabilities.streaming
    assert_equal "compute", card.skills.first.name
  end


  def test_with_provider
    card = minimal_card
    card.provider = A2A::Models::AgentProvider.new(organization: "Acme", url: "https://acme.example.com")
    h = card.to_h
    card2 = A2A::Models::AgentCard.from_hash(h)
    assert_instance_of A2A::Models::AgentProvider, card2.provider
    assert_equal "Acme", card2.provider.organization
  end
end


class TestAgentCardParts < Minitest::Test
  M = A2A::Models

  def test_skill_id_comes_from_the_name
    assert_equal "ask-me", M::AgentSkill.new(name: "Ask Me!").id
    assert_equal "own", M::AgentSkill.new(name: "Ask", id: "own").id
  end


  def test_required_lists_must_not_be_empty
    refute M::AgentSkill.new(name: "a", description: "b").valid?
    assert M::AgentSkill.new(name: "a", description: "b", tags: ["c"]).valid?
  end


  def test_interface_defaults
    interface = M::AgentInterface.new(url: "https://x")
    assert interface.valid?
    assert_equal %w[JSONRPC 1.0], [interface.protocol_binding, interface.protocol_version]
  end
end


class TestSecurityScheme < Minitest::Test
  S = A2A::Models::SecurityScheme

  def test_factories
    { S.http(scheme: "bearer", bearer_format: "JWT") => "httpAuthSecurityScheme",
      S.api_key(location: "header", name: "X-Api-Key") => "apiKeySecurityScheme",
      S.oauth2(flows: { "deviceCode" => {} }) => "oauth2SecurityScheme",
      S.open_id_connect(open_id_connect_url: "https://x") => "openIdConnectSecurityScheme",
      S.mutual_tls(description: "certs") => "mtlsSecurityScheme" }.each do |scheme, member|
      assert scheme.valid?, member
      assert_equal [member], scheme.to_h.keys
      assert_equal scheme, S.from_hash(scheme.to_h)
    end
  end


  def test_exactly_one_scheme
    refute S.new.valid?
    refute S.http(scheme: nil).valid?
    both = S.http(scheme: "basic")
    both.mtls_security_scheme = S::MutualTLS.new
    refute both.valid?
  end
end
