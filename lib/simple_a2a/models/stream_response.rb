# frozen_string_literal: true

module A2A
  module Models
    # Wrapper around exactly one of the things a stream or webhook can carry.
    # The member name says which one it is.
    class StreamResponse < Base
      attribute :task,            type: Task
      attribute :message,         type: Message
      attribute :status_update,   type: TaskStatusUpdateEvent
      attribute :artifact_update, type: TaskArtifactUpdateEvent

      def self.wrap(event)
        name, = attributes.find { |_, opts| event.is_a?(opts[:type]) }
        raise ArgumentError, "cannot stream a #{event.class}" unless name

        new(name => event)
      end


      def task?            = !task.nil?
      def message?         = !message.nil?
      def status_update?   = !status_update.nil?
      def artifact_update? = !artifact_update.nil?


      def payload
        task || message || status_update || artifact_update
      end


      def valid?
        [task, message, status_update, artifact_update].compact.one?
      end
    end
  end
end
