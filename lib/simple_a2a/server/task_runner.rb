# frozen_string_literal: true

require "async"

module A2A
  module Server
    # Runs the executor for one task and makes sure that everything it did is
    # stored and published, including what the executor did not emit itself.
    class TaskRunner
      # Runs the block in a task of its own on the current reactor, so that it
      # outlives the HTTP request that started it.
      def self.detach(&)
        Async::Task.run(Fiber.scheduler, &)
      end


      def initialize(storage:, executor:, registry:, notifier: nil)
        @storage  = storage
        @executor = executor
        @registry = registry
        @notifier = notifier
      end


      # Returns when the executor does. Raises what the executor raises.
      def run(task:, message:, resume: false)
        broadcast = start_broadcast(task)
        execute(task, message, broadcast, resume: resume)
      ensure
        end_broadcast(task, broadcast) if broadcast
      end


      # Returns at once. Must be called inside a reactor.
      #
      # @yieldparam broadcast [TaskBroadcast] before the executor starts, so
      #   that a subscriber misses nothing
      def run_async(task:, message:, resume: false)
        broadcast = start_broadcast(task)
        yield broadcast if block_given?

        self.class.detach do
          execute(task, message, broadcast, resume: resume)
        rescue StandardError => e
          broadcast.error(e.message)
        ensure
          end_broadcast(task, broadcast)
        end
      end


      def running?(task) = !@registry.find(task.id).nil?


      # Asks the executor to cancel, and ends any streams of the task.
      def cancel(task)
        broadcast = @registry.find(task.id) || new_broadcast(task)
        @executor.cancel(build_context(task, nil, broadcast))
        publish_unseen(task, broadcast)
        @storage.save(task)
        broadcast.close if task.terminal?
      end

      private

      def start_broadcast(task)
        new_broadcast(task).tap { |broadcast| @registry.register(task.id, broadcast) }
      end


      def end_broadcast(task, broadcast)
        @registry.unregister(task.id)
        broadcast.close
      end


      def new_broadcast(task)
        notifier = @notifier
        TaskBroadcast.new(
          on_event: notifier && ->(event) { notifier.call(task, event) },
          # From an earlier turn; subscribers get those with the task itself.
          artifact_ids: task.artifacts.map(&:artifact_id)
        )
      end


      def execute(task, message, broadcast, resume:)
        @executor.call(build_context(task, message, broadcast, resume: resume))
        publish_unseen(task, broadcast)
        @storage.save(task)
      rescue StandardError => e
        record_failure(task, e, broadcast)
        raise
      end


      def build_context(task, message, broadcast, resume: false)
        args = { task: task, message: message, storage: @storage, event_router: broadcast }
        resume ? ResumeContext.new(**args, resume_message: message) : Context.new(**args)
      end


      def record_failure(task, error, broadcast)
        return if task.terminal?

        task.fail!(message: error.message)
        @storage.save(task)
        publish_unseen(task, broadcast)
      end


      # Executors may change a task without emitting. Subscribers still have to
      # see its artifacts and final status.
      def publish_unseen(task, broadcast)
        artifacts = task.artifacts.reject { |artifact| broadcast.seen_artifact?(artifact) }
        if broadcast.seen_status?(task.status)
          # Nothing may follow the final status except a snapshot of the task.
          broadcast.publish(task.id, task.snapshot) if artifacts.any?
          return
        end

        context = build_context(task, nil, broadcast)
        artifacts.each { |artifact| context.emit_artifact(artifact, last_chunk: true) }
        context.emit_status
      end
    end
  end
end
