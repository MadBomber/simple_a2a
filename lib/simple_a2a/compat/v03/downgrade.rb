# frozen_string_literal: true

module A2A
  module Compat
    module V03
      # 1.0 hashes in, 0.3 hashes out.
      module Downgrade
        RESULTS = {
          "SendMessage" => ->(result) { response(result) },
          "GetTask" => ->(result) { task(result) },
          "CancelTask" => ->(result) { task(result) },
          "GetExtendedAgentCard" => ->(result) { Card.downgrade(result) },
          "CreateTaskPushNotificationConfig" => ->(result) { push_config(result) },
          "GetTaskPushNotificationConfig" => ->(result) { push_config(result) },
          "ListTaskPushNotificationConfigs" => ->(result) { result["configs"].map { |c| push_config(c) } },
          "DeleteTaskPushNotificationConfig" => ->(_result) {}
        }.freeze

        module_function

        def method_name(method)
          METHODS.key(method) or
            raise UnsupportedOperationError, "#{method} does not exist in A2A #{Protocol::V0_3}"
        end


        def params(method, params)
          case method
          when "SendMessage", "SendStreamingMessage" then send_params(params)
          when "CreateTaskPushNotificationConfig"    then push_config(params)
          when *PUSH_CONFIG_LOOKUPS
            V03.rename_keys(params, "taskId" => "id", "id" => "pushNotificationConfigId")
          else params
          end
        end


        def result(method, result)
          converter = RESULTS[method]
          converter ? converter.call(result) : result
        end


        # A StreamResponse or SendMessageResponse, as an object with a "kind".
        def response(hash)
          name, value = hash.first
          case name
          when "task"           then task(value)
          when "message"        then message(value)
          when "statusUpdate"   then status_update(value)
          when "artifactUpdate" then artifact_update(value)
          else raise InvalidAgentResponseError, "Unknown response member: #{name.inspect}"
          end
        end


        def send_params(params)
          params = params.dup
          V03.convert(params, "message") { |hash| message(hash) }
          V03.convert(params, "configuration") { |hash| configuration(hash) }
        end


        def configuration(hash)
          result = hash.except("returnImmediately", "taskPushNotificationConfig")
          result["blocking"] = !hash["returnImmediately"]
          config = hash["taskPushNotificationConfig"]
          result["pushNotificationConfig"] = push_config(config)["pushNotificationConfig"] if config
          result
        end


        def task(hash)
          hash = { "kind" => "task" }.merge(hash)
          V03.convert(hash, "status") { |value| status(value) }
          V03.convert(hash, "artifacts") { |list| list.map { |value| artifact(value) } }
          V03.convert(hash, "history") { |list| list.map { |value| message(value) } }
        end


        def status(hash)
          hash = hash.dup
          V03.convert(hash, "state") { |state| STATES.key(state) || "unknown" }
          V03.convert(hash, "message") { |value| message(value) }
        end


        def message(hash)
          hash = { "kind" => "message" }.merge(hash)
          V03.convert(hash, "role") { |role| ROLES.key(role) || role }
          V03.convert(hash, "parts") { |parts| parts.map { |value| part(value) } }
        end


        def artifact(hash)
          V03.convert(hash.dup, "parts") { |parts| parts.map { |value| part(value) } }
        end


        def part(hash)
          base = hash.slice("metadata")
          if hash["text"]
            base.merge("kind" => "text", "text" => hash["text"])
          elsif hash.key?("data")
            # 0.3 data parts hold an object; 1.0 allows any JSON value.
            data = hash["data"]
            base.merge("kind" => "data", "data" => data.is_a?(Hash) ? data : { "value" => data })
          else
            base.merge("kind" => "file",
                       "file" => { "bytes" => hash["raw"], "uri" => hash["url"],
                                   "name" => hash["filename"], "mimeType" => hash["mediaType"] }.compact)
          end
        end


        def status_update(hash)
          state = hash.dig("status", "state")
          final = Models::Types::TaskState.terminal?(state) || Models::Types::TaskState.interrupted?(state)
          V03.convert({ "kind" => "status-update", "final" => final }.merge(hash), "status") do |value|
            status(value)
          end
        end


        def artifact_update(hash)
          V03.convert({ "kind" => "artifact-update" }.merge(hash), "artifact") { |value| artifact(value) }
        end


        def push_config(hash)
          config = hash.except("taskId", "tenant")
          V03.convert(config, "authentication") do |auth|
            { "schemes" => [auth["scheme"]], "credentials" => auth["credentials"] }.compact
          end
          { "taskId" => hash["taskId"], "pushNotificationConfig" => config }.compact
        end
      end
    end
  end
end
