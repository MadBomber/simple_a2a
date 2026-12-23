# frozen_string_literal: true

module A2A
  module Compat
    module V03
      # 0.3 hashes in, 1.0 hashes out.
      module Upgrade
        module_function

        def params(method, params)
          case method
          when "SendMessage", "SendStreamingMessage" then send_params(params)
          when "CreateTaskPushNotificationConfig"    then push_config(params)
          when *PUSH_CONFIG_LOOKUPS
            V03.rename_keys(params, "id" => "taskId", "pushNotificationConfigId" => "id")
          else params
          end
        end


        def result(method, result)
          case method
          when "SendMessage"                      then response(result)
          when "GetTask", "CancelTask"            then task(result)
          when "GetExtendedAgentCard"             then Card.upgrade(result)
          when "CreateTaskPushNotificationConfig", "GetTaskPushNotificationConfig"
            push_config(result)
          when "ListTaskPushNotificationConfigs"
            { "configs" => result.map { |config| push_config(config) }, "nextPageToken" => "" }
          else result
          end
        end


        # Anything told apart by "kind", as a StreamResponse or
        # SendMessageResponse.
        def response(hash)
          case hash["kind"]
          when "message"         then { "message" => message(hash) }
          when "status-update"   then { "statusUpdate" => status_update(hash) }
          when "artifact-update" then { "artifactUpdate" => artifact_update(hash) }
          else { "task" => task(hash) }
          end
        end


        def send_params(params)
          params = params.dup
          V03.convert(params, "message") { |hash| message(hash) }
          V03.convert(params, "configuration") { |hash| configuration(hash) }
        end


        def configuration(hash)
          result = hash.except("blocking", "pushNotificationConfig")
          result["returnImmediately"] = true if hash["blocking"] == false
          config = hash["pushNotificationConfig"]
          result["taskPushNotificationConfig"] = push_config("pushNotificationConfig" => config) if config
          result
        end


        def task(hash)
          hash = hash.except("kind")
          V03.convert(hash, "status") { |value| status(value) }
          V03.convert(hash, "artifacts") { |list| list.map { |value| artifact(value) } }
          V03.convert(hash, "history") { |list| list.map { |value| message(value) } }
        end


        def status(hash)
          hash = hash.dup
          V03.convert(hash, "state") { |state| STATES.fetch(state, state) }
          V03.convert(hash, "message") { |value| message(value) }
        end


        def message(hash)
          return hash unless hash.is_a?(Hash)

          hash = hash.except("kind")
          V03.convert(hash, "role") { |role| ROLES.fetch(role, role) }
          V03.convert(hash, "parts") { |parts| parts.map { |value| part(value) } }
        end


        def artifact(hash)
          V03.convert(hash.dup, "parts") { |parts| parts.map { |value| part(value) } }
        end


        def part(hash)
          file = hash["file"]
          case hash["kind"]
          when "text" then hash.except("kind").merge("mediaType" => "text/plain")
          when "data" then hash.except("kind").merge("mediaType" => "application/json")
          when "file"
            { "raw" => file["bytes"], "url" => file["uri"], "filename" => file["name"],
              "mediaType" => file["mimeType"], "metadata" => hash["metadata"] }.compact
          else hash.except("kind")
          end
        end


        def status_update(hash)
          V03.convert(hash.except("kind", "final"), "status") { |value| status(value) }
        end


        def artifact_update(hash)
          V03.convert(hash.except("kind"), "artifact") { |value| artifact(value) }
        end


        # 0.3 nests the config under its task and allows one config per task
        # unless ids are given, so the task id stands in for a missing id.
        def push_config(hash)
          config = hash["pushNotificationConfig"]
          return hash unless config.is_a?(Hash)

          result = { "taskId" => hash["taskId"], "id" => hash["taskId"] }.compact.merge(config)
          V03.convert(result, "authentication") do |auth|
            { "scheme" => Array(auth["schemes"]).first, "credentials" => auth["credentials"] }.compact
          end
        end
      end
    end
  end
end
