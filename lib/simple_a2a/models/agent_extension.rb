# frozen_string_literal: true

module A2A
  module Models
    class AgentExtension < Base
      attribute :uri,      required: true
      attribute :description
      attribute :required, default: false
      attribute :params

      def required? = !!required
    end
  end
end
