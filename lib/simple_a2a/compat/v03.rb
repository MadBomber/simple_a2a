# frozen_string_literal: true

module A2A
  module Compat
    # Translates JSON hashes between A2A 0.3 and 1.0, so the rest of the gem
    # only ever deals with 1.0. Used by the server for 0.3 clients and by the
    # client for 0.3 servers.
    module V03
      METHODS = {
        "message/send" => "SendMessage",
        "message/stream" => "SendStreamingMessage",
        "tasks/get" => "GetTask",
        "tasks/cancel" => "CancelTask",
        "tasks/resubscribe" => "SubscribeToTask",
        "tasks/pushNotificationConfig/set" => "CreateTaskPushNotificationConfig",
        "tasks/pushNotificationConfig/get" => "GetTaskPushNotificationConfig",
        "tasks/pushNotificationConfig/list" => "ListTaskPushNotificationConfigs",
        "tasks/pushNotificationConfig/delete" => "DeleteTaskPushNotificationConfig",
        "agent/getAuthenticatedExtendedCard" => "GetExtendedAgentCard"
      }.freeze

      STATES = Models::Types::TaskState::ALL.to_h do |state|
        [state.delete_prefix("TASK_STATE_").downcase.tr("_", "-"), state]
      end.freeze

      ROLES = { "user" => Models::Types::Role::USER, "agent" => Models::Types::Role::AGENT }.freeze

      # 0.3 security scheme "type" => 1.0 member name
      SCHEMES = {
        "apiKey" => "apiKeySecurityScheme",
        "http" => "httpAuthSecurityScheme",
        "oauth2" => "oauth2SecurityScheme",
        "openIdConnect" => "openIdConnectSecurityScheme",
        "mutualTLS" => "mtlsSecurityScheme"
      }.freeze

      # 0.3 names a config "pushNotificationConfigId" and its task "id".
      PUSH_CONFIG_LOOKUPS = %w[
        GetTaskPushNotificationConfig ListTaskPushNotificationConfigs DeleteTaskPushNotificationConfig
      ].freeze

      def self.rename_keys(hash, names)
        hash.to_h { |key, value| [names.fetch(key, key), value] }
      end


      # Applies the block to hash[key] when the key is present.
      def self.convert(hash, key)
        hash[key] = yield(hash[key]) if hash[key]
        hash
      end
    end
  end
end
