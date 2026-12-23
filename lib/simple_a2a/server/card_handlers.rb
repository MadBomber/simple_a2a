# frozen_string_literal: true

require "digest"

module A2A
  module Server
    module CardHandlers
      CARD_MAX_AGE = 300 # seconds

      private

      # Public card, with HTTP caching (spec 8.6). A client that names no
      # version may be a 0.3 one, so it gets a card that both can read.
      def serve_agent_card(request)
        body = JSON.generate(card_for_version(self.class.agent_card.to_h))
        etag = %("#{Digest::SHA256.hexdigest(body)}")

        response["Cache-Control"] = "public, max-age=#{CARD_MAX_AGE}"
        response["Vary"]          = "A2A-Version"
        response["ETag"]          = etag
        request.halt(304) if request.env["HTTP_IF_NONE_MATCH"] == etag

        response["Content-Type"] = "application/json"
        body
      end


      def card_for_version(hash)
        protocol_version == Protocol::V0_3 ? Compat::V03::Card.downgrade(hash) : hash
      end


      def handle_extended_card(_params)
        unless self.class.agent_card&.capabilities&.extended_agent_card
          raise UnsupportedOperationError, "This agent has no extended agent card"
        end

        card = self.class.extended_agent_card
        card = card.call(request.env) if card.respond_to?(:call)
        raise ExtendedAgentCardNotConfiguredError, "No extended agent card is configured" unless card

        card.to_h
      end
    end
  end
end
