# frozen_string_literal: true

module A2A
  module Compat
    module V03
      # Agent card translation, both ways.
      module Card
        OLD_FIELDS = %w[
          url preferredTransport protocolVersion additionalInterfaces
          supportsAuthenticatedExtendedCard security
        ].freeze

        module_function

        # A card that already has the 1.0 fields only loses the 0.3 ones.
        def upgrade(hash)
          result = hash.except(*OLD_FIELDS)
          convert_schemes(result) { |scheme| upgrade_scheme(scheme) }
          return result if hash.key?("supportedInterfaces")

          extended = hash["supportsAuthenticatedExtendedCard"] || false
          result["supportedInterfaces"] = upgrade_interfaces(hash)
          result["capabilities"] = { **hash.fetch("capabilities", {}), "extendedAgentCard" => extended }
          requirements = hash["security"]&.map { |value| upgrade_requirement(value) }
          result["securityRequirements"] = requirements if requirements
          result
        end


        # Adds the 0.3 fields and keeps the 1.0 ones, so that either kind of
        # client can read the card.
        def downgrade(hash)
          result = hash.merge("protocolVersion" => "0.3.0", **downgrade_interfaces(hash))
          result["supportsAuthenticatedExtendedCard"] =
            hash.dig("capabilities", "extendedAgentCard") || false
          convert_schemes(result) { |scheme| downgrade_scheme(scheme) }
          requirements = hash["securityRequirements"]&.map { |value| downgrade_requirement(value) }
          result["security"] = requirements if requirements
          result
        end


        def convert_schemes(card, &)
          V03.convert(card, "securitySchemes") { |schemes| schemes.transform_values(&) }
        end


        def upgrade_interfaces(card)
          main = { "url" => card["url"], "transport" => card["preferredTransport"] || "JSONRPC" }
          [main, *card["additionalInterfaces"]].uniq.map do |interface|
            { "url" => interface["url"], "protocolBinding" => interface["transport"],
              "protocolVersion" => Protocol::V0_3 }
          end
        end


        def downgrade_interfaces(card)
          interfaces = card.fetch("supportedInterfaces", []).map do |interface|
            { "url" => interface["url"], "transport" => interface["protocolBinding"] }
          end
          main = interfaces.find { |interface| interface["transport"] == "JSONRPC" } || interfaces.first
          return {} unless main

          { "url" => main["url"], "preferredTransport" => main["transport"],
            "additionalInterfaces" => interfaces }
        end


        def upgrade_scheme(hash)
          return hash.slice(*SCHEMES.values) if hash.keys.intersect?(SCHEMES.values)

          member = SCHEMES[hash["type"]] or return hash
          { member => V03.rename_keys(hash.except("type"), "in" => "location") }
        end


        def downgrade_scheme(hash)
          member, details = hash.find { |name, _| SCHEMES.value?(name) }
          return hash unless member

          { **hash, "type" => SCHEMES.key(member), **V03.rename_keys(details, "location" => "in") }
        end


        def upgrade_requirement(hash)
          { "schemes" => hash.transform_values { |scopes| { "list" => scopes } } }
        end


        def downgrade_requirement(hash)
          hash.fetch("schemes", {}).transform_values { |scopes| scopes["list"] || [] }
        end
      end
    end
  end
end
