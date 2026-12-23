# frozen_string_literal: true

module A2A
  module Models
    class AgentSkill < Base
      attribute :id,          required: true
      attribute :name,        required: true
      attribute :description, required: true
      attribute :tags,        default: -> { [] }, required: true
      attribute :examples
      attribute :input_modes
      attribute :output_modes
      attribute :security_requirements

      # The protocol requires an id; one is derived from the name if not given.
      def initialize(**kwargs)
        super
        self.id ||= name.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "") if name
      end
    end
  end
end
