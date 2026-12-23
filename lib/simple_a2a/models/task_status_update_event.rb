# frozen_string_literal: true

module A2A
  module Models
    class TaskStatusUpdateEvent < Base
      attribute :task_id,    required: true
      attribute :context_id, required: true
      attribute :status,     type: TaskStatus, required: true
      attribute :metadata

      # A2A 1.0 has no "final" flag: a terminal or interrupted state ends the
      # stream.
      def final? = status.terminal? || status.interrupted?
    end
  end
end
