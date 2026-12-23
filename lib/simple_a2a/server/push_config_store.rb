# frozen_string_literal: true

module A2A
  module Server
    # In-memory webhook registrations. A task may have several, told apart by
    # config id.
    class PushConfigStore
      def initialize
        @configs = {}
        @mutex   = Mutex.new
      end


      # Assigns an id to a config without one. A config with the same id is
      # replaced.
      def set(task_id, config)
        config.task_id = task_id
        config.id    ||= SecureRandom.uuid
        @mutex.synchronize { (@configs[task_id] ||= {})[config.id] = config }
        config
      end


      # Without a config_id, returns the first config of the task.
      def get(task_id, config_id = nil)
        @mutex.synchronize do
          configs = @configs.fetch(task_id, {})
          config_id ? configs[config_id] : configs.values.first
        end
      end


      # Without a config_id, deletes every config of the task.
      def delete(task_id, config_id = nil)
        @mutex.synchronize do
          config_id ? @configs[task_id]&.delete(config_id) : @configs.delete(task_id)
        end
      end


      def list(task_id)
        @mutex.synchronize { @configs.fetch(task_id, {}).values }
      end
    end
  end
end
