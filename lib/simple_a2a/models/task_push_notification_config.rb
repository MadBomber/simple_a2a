# frozen_string_literal: true

module A2A
  module Models
    class TaskPushNotificationConfig < Base
      attribute :tenant
      attribute :id
      attribute :task_id
      attribute :url,            required: true
      attribute :token
      attribute :authentication, type: AuthenticationInfo

      # Version spoken by the client that registered the webhook; it decides
      # the payload format. Not part of the protocol, so never serialized.
      attr_writer :protocol_version

      def protocol_version = @protocol_version || Protocol::LATEST


      def valid?
        !url.to_s.empty?
      end
    end
  end
end
