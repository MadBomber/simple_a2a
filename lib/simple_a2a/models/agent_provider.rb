# frozen_string_literal: true

module A2A
  module Models
    class AgentProvider < Base
      attribute :organization, required: true
      attribute :url,          required: true
    end
  end
end
