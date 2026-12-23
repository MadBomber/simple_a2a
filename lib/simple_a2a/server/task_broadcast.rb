# frozen_string_literal: true

require "ractor_queue"

module A2A
  module Server
    class TaskBroadcast
      DONE = :done

      BroadcastError = Struct.new(:message)

      # @param on_event [#call, nil] also given each published event
      # @param artifact_ids [Array<String>] artifacts that need no publishing
      def initialize(on_event: nil, artifact_ids: [])
        @queues       = []
        @mutex        = Mutex.new
        @on_event     = on_event
        @last_status  = nil
        @artifact_ids = artifact_ids.dup
      end


      def subscribe(capacity: 64)
        RactorQueue.new(capacity: capacity).tap do |q|
          @mutex.synchronize { @queues << q }
        end
      end


      def unsubscribe(queue)
        @mutex.synchronize { @queues.delete(queue) }
      end


      # Duck-type compatible with the old EventRouter interface.
      # task_id is accepted but ignored — the broadcast is already task-scoped.
      def publish(_task_id, event)
        snapshot = @mutex.synchronize { @queues.dup }
        snapshot.each { |q| q.async_push(event) }
        remember(event)
        @on_event&.call(event)
      end


      def seen_status?(status)
        status.equal?(@last_status)
      end


      def seen_artifact?(artifact)
        @artifact_ids.include?(artifact.artifact_id)
      end


      def error(message)
        ev = BroadcastError.new(message)
        snapshot = @mutex.synchronize { @queues.dup }
        snapshot.each { |q| q.async_push(ev) }
      end


      def close
        snapshot = @mutex.synchronize { @queues.dup }
        snapshot.each { |q| q.async_push(DONE) }
      end

      private

      def remember(event)
        case event
        when Models::TaskStatusUpdateEvent   then @last_status = event.status
        when Models::TaskArtifactUpdateEvent then @artifact_ids << event.artifact.artifact_id
        end
      end
    end
  end
end
