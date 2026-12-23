# frozen_string_literal: true

module A2A
  module Models
    # A JWS signature over the card. Carried as-is: this gem neither signs nor
    # verifies cards.
    class AgentCardSignature < Base
      attribute :protected, required: true
      attribute :signature, required: true
      attribute :header
    end
  end
end
