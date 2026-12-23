# frozen_string_literal: true

module A2A
  module Models
    module Types
      # Enum values are the ProtoJSON names from the A2A 1.0 specification.
      module TaskState
        SUBMITTED      = "TASK_STATE_SUBMITTED"
        WORKING        = "TASK_STATE_WORKING"
        COMPLETED      = "TASK_STATE_COMPLETED"
        FAILED         = "TASK_STATE_FAILED"
        CANCELED       = "TASK_STATE_CANCELED"
        REJECTED       = "TASK_STATE_REJECTED"
        INPUT_REQUIRED = "TASK_STATE_INPUT_REQUIRED"
        AUTH_REQUIRED  = "TASK_STATE_AUTH_REQUIRED"

        TERMINAL    = [COMPLETED, FAILED, CANCELED, REJECTED].freeze
        INTERRUPTED = [INPUT_REQUIRED, AUTH_REQUIRED].freeze
        ACTIVE      = [SUBMITTED, WORKING].freeze
        ALL         = (TERMINAL + INTERRUPTED + ACTIVE).freeze

        def self.terminal?(state)    = TERMINAL.include?(state)
        def self.interrupted?(state) = INTERRUPTED.include?(state)
        def self.active?(state)      = ACTIVE.include?(state)
      end


      module Role
        USER  = "ROLE_USER"
        AGENT = "ROLE_AGENT"
        ALL   = [USER, AGENT].freeze
      end


      module BindingType
        JSON_RPC = "JSONRPC"
        HTTP     = "HTTP+JSON"
        GRPC     = "GRPC"
      end
    end
  end
end
