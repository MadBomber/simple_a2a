# frozen_string_literal: true

module A2A
  module Server
    # Reads request parameters, raising InvalidParamsError for bad ones.
    module Params
      module_function

      def required(params, name)
        value = params[name]
        invalid!(name, "#{name} is required") if value.nil? || value == ""
        value
      end


      def integer(params, name, range)
        value = params[name]
        return if value.nil?
        return value if value.is_a?(Integer) && range.cover?(value)

        limits = range.end ? "between #{range.begin} and #{range.end}" : "#{range.begin} or more"
        invalid!(name, "#{name} must be an integer, #{limits}")
      end


      def history_length(params)
        integer(params, "historyLength", 0..)
      end


      def enum(params, name, values)
        value = params[name]
        return if value.nil? || value == ""
        return value if values.include?(value)

        invalid!(name, "#{name} must be one of: #{values.join(", ")}")
      end


      def time(params, name)
        value = params[name]
        Time.iso8601(value) if value
      rescue ArgumentError, TypeError
        invalid!(name, "#{name} must be an ISO 8601 timestamp")
      end


      def message(params)
        hash = required(params, "message")
        invalid!("message", "message must be an object") unless hash.is_a?(Hash)

        message = Models::Message.from_hash(hash)
        return message if message.valid?

        roles = Models::Types::Role::ALL
        unless roles.include?(message.role)
          invalid!("message.role", "role must be one of: #{roles.join(", ")}")
        end
        invalid!("message.parts", "at least one part is required, each with exactly one of " \
                                  "text, raw, url or data")
      end


      def invalid!(field, message)
        raise JsonRpc::InvalidParamsError.new(message, field: field)
      end
    end
  end
end
