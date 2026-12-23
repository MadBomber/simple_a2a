# frozen_string_literal: true

module A2A
  module Server
    # Sends each task event to the webhooks registered for the task.
    #
    # Inside a reactor delivery happens in the background, one event at a time
    # per task so that a webhook sees events in order. Without one it happens
    # before #call returns.
    class PushNotifier
      def initialize(sender:, store:)
        @sender = sender
        @store  = store
        @jobs   = {} # task id => deliveries still to make
        @mutex  = Mutex.new
      end


      def call(task, event)
        configs = @store.list(task.id)
        return if configs.empty?

        # Rendered now: the task may have moved on by the time this is sent.
        event    = event.snapshot if event.is_a?(Models::Task)
        snapshot = task.snapshot
        in_order(task.id) { deliver(configs, snapshot, event) }
      end


      def deliver(configs, task, event)
        configs.each do |config|
          # 0.3 webhooks are sent the whole task.
          legacy = config.protocol_version == Protocol::V0_3
          @sender.deliver(config, legacy ? task : event)
        end
      end

      private

      def in_order(task_id, &job)
        return job.call unless Async::Task.current?

        idle = @mutex.synchronize do
          jobs = (@jobs[task_id] ||= [])
          jobs << job
          jobs.size == 1
        end
        TaskRunner.detach { work_off(task_id, job) } if idle
      end


      def work_off(task_id, job)
        while job
          begin
            job.call
          rescue StandardError => e
            A2A.logger&.warn("PushNotifier: #{e.class}: #{e.message}")
          end
          job = next_job(task_id)
        end
      end


      # Drops the job just done and returns the one after it.
      def next_job(task_id)
        @mutex.synchronize do
          jobs = @jobs[task_id]
          jobs.shift
          @jobs.delete(task_id) if jobs.empty?
          jobs.first
        end
      end
    end
  end
end
