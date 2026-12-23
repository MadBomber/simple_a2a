# frozen_string_literal: true

module A2A
  module Models
    class AgentCard < Base
      attribute :name,                 required: true
      attribute :description,          required: true
      attribute :supported_interfaces, type: [AgentInterface], default: -> { [] }, required: true
      attribute :provider,             type: AgentProvider
      attribute :version,              required: true
      attribute :documentation_url
      attribute :capabilities,         type: AgentCapabilities, required: true
      attribute :security_schemes,     type: { map: SecurityScheme }, default: -> { {} }
      attribute :security_requirements, default: -> { [] }
      attribute :default_input_modes,  default: -> { ["text/plain"] }, required: true
      attribute :default_output_modes, default: -> { ["text/plain"] }, required: true
      attribute :skills,               type: [AgentSkill], default: -> { [] }, required: true
      attribute :signatures,           type: [AgentCardSignature], default: -> { [] }
      attribute :icon_url
    end
  end
end
