# frozen_string_literal: true

module A2A
  module Server
    module TaskHandlers
      private

      def find_task!(params, name = "id")
        id = Params.required(params, name)
        self.class.storage.find(id) or
          raise TaskNotFoundError.new("Task #{id} not found", metadata: { "taskId" => id.to_s })
      end


      def handle_send(params)
        configuration  = send_configuration(params)
        history_length = Params.history_length(params["configuration"] || {})
        task, message, resume = accept_message(params)

        if configuration.return_immediately? && Async::Task.current?
          # Rendered first, so that the reply shows the task as accepted.
          response = task.to_response(history_length: history_length)
          self.class.runner.run_async(task: task, message: message, resume: resume)
        else
          self.class.runner.run(task: task, message: message, resume: resume)
          response = task.to_response(history_length: history_length)
        end
        { "task" => response }
      end


      # Finds or creates the task a message belongs to and records the message
      # in its history (spec 3.4).
      #
      # @return [Array(Models::Task, Models::Message, Boolean)] the last is
      #   true when the message continues an existing task
      def accept_message(params)
        message = Params.message(params)
        config  = params.dig("configuration", "taskPushNotificationConfig")
        push_guard! if config

        resume = !message.task_id.to_s.empty?
        task   = resume ? continued_task(message) : new_task(message)
        message.task_id    = task.id
        message.context_id = task.context_id

        store_push_config(task, config) if config
        task.add_message(message)
        self.class.storage.save(task)
        [task, message, resume]
      end


      def new_task(message)
        context_id = message.context_id unless message.context_id.to_s.empty?
        Models::Task.new(
          context_id: context_id,
          status: Models::TaskStatus.new(state: Models::Types::TaskState::SUBMITTED)
        )
      end


      def continued_task(message)
        task = find_task!({ "taskId" => message.task_id }, "taskId")
        unless [nil, "", task.context_id].include?(message.context_id)
          Params.invalid!("message.contextId", "contextId does not match task #{task.id}")
        end
        raise UnsupportedOperationError, "Task #{task.id} is in a terminal state" if task.terminal?
        if self.class.runner.running?(task)
          raise UnsupportedOperationError, "Task #{task.id} is still working on an earlier message"
        end

        task
      end


      def send_configuration(params)
        hash = params["configuration"] || {}
        Params.invalid!("configuration", "configuration must be an object") unless hash.is_a?(Hash)

        Models::SendMessageConfiguration.from_hash(hash)
      end


      def handle_get(params)
        history_length = Params.history_length(params)
        find_task!(params).to_response(history_length: history_length)
      end


      def handle_list(params)
        TaskQuery.new(params).call(self.class.storage.list)
      end


      def handle_cancel(params)
        task = find_task!(params)
        raise TaskNotCancelableError, "Task #{task.id} is already in a terminal state" if task.terminal?

        self.class.runner.cancel(task)
        task.to_response
      end
    end
  end
end
