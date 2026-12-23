# frozen_string_literal: true

module A2A
  module Server
    module PushHandlers
      private

      def push_guard!
        return if self.class.agent_card&.capabilities&.push_notifications

        raise PushNotificationNotSupportedError, "This agent does not support push notifications"
      end


      def handle_push_create(params)
        push_guard!
        task = find_task!(params, "taskId")
        store_push_config(task, params).to_h
      end


      def handle_push_get(params)
        push_guard!
        task   = find_task!(params, "taskId")
        # 0.3 clients may leave the config id out.
        id     = protocol_version == Protocol::V0_3 ? params["id"] : Params.required(params, "id")
        config = self.class.push_config_store.get(task.id, id)
        raise TaskNotFoundError, "No such push notification config for task #{task.id}" unless config

        config.to_h
      end


      def handle_push_list(params)
        push_guard!
        task = find_task!(params, "taskId")
        { "configs" => self.class.push_config_store.list(task.id).map(&:to_h), "nextPageToken" => "" }
      end


      def handle_push_delete(params)
        push_guard!
        task = find_task!(params, "taskId")
        self.class.push_config_store.delete(task.id, Params.required(params, "id"))
        {}
      end


      # @param hash [Hash] a TaskPushNotificationConfig
      def store_push_config(task, hash)
        config = Models::TaskPushNotificationConfig.from_hash(hash)
        Params.invalid!("url", "url is required") unless config.valid?

        config.protocol_version = protocol_version
        self.class.push_config_store.set(task.id, config)
      end
    end
  end
end
