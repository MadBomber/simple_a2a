# frozen_string_literal: true

module A2A
  module Server
    class Context
      attr_reader :task, :message, :storage, :event_router, :config

      def initialize(task:, message:, storage:, event_router:, config: nil)
        @task         = task
        @message      = message
        @storage      = storage
        @event_router = event_router
        @config       = config || {}
      end


      def save_task
        storage.save(task)
      end


      # @param final [Boolean] ignored; A2A 1.0 derives it from the state.
      #   Accepted so that executors written for earlier versions still work.
      def emit_status(final: nil) # rubocop:disable Lint/UnusedMethodArgument
        event = Models::TaskStatusUpdateEvent.new(
          task_id: task.id,
          context_id: task.context_id,
          status: task.status
        )
        storage.save(task)
        event_router.publish(task.id, event)
      end


      def emit_artifact(artifact, append: false, last_chunk: false)
        event = Models::TaskArtifactUpdateEvent.new(
          task_id: task.id,
          context_id: task.context_id,
          artifact: artifact,
          append: append,
          last_chunk: last_chunk
        )
        event_router.publish(task.id, event)
      end
    end
  end
end
