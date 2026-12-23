# frozen_string_literal: true

module A2A
  module Models
    class AgentInterface < Base
      attribute :url,              required: true
      attribute :protocol_binding, default: Types::BindingType::JSON_RPC, required: true
      attribute :protocol_version, default: Protocol::LATEST, required: true
      attribute :tenant
    end
  end
end
