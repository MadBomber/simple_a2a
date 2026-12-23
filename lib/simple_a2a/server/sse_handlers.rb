# frozen_string_literal: true

module A2A
  module Server
    module SseHandlers
      private

      def streaming_guard!
        return if self.class.agent_card&.capabilities&.streaming

        raise UnsupportedOperationError, "This agent does not support streaming"
      end


      # Every stream starts with the task as it is now (spec 3.1.2, 3.1.6).
      def handle_send_stream(rpc_req, params)
        streaming_guard!
        send_configuration(params)
        task, message, resume = accept_message(params)
        output = ::Protocol::HTTP::Body::Writable.new
        output.write(sse_frame(rpc_req.id, task))

        self.class.runner.run_async(task: task, message: message, resume: resume) do |broadcast|
          run_sse_writer_async(rpc_req.id, output, broadcast)
        end
        output
      end


      def handle_subscribe(rpc_req, params)
        streaming_guard!
        task = find_task!(params)
        raise UnsupportedOperationError, "Task #{task.id} is in a terminal state" if task.terminal?

        output = ::Protocol::HTTP::Body::Writable.new
        output.write(sse_frame(rpc_req.id, task))
        if (broadcast = self.class.broadcast_registry.find(task.id))
          run_sse_writer_async(rpc_req.id, output, broadcast)
        else
          # Waiting for the client's next message: there is nothing to follow.
          output.close_write
        end
        output
      end


      def run_sse_writer_async(rpc_id, output, broadcast)
        queue = broadcast.subscribe
        TaskRunner.detach do
          write_events(rpc_id, output, queue)
        ensure
          broadcast.unsubscribe(queue)
          safely_close_write(output)
        end
      end


      def write_events(rpc_id, output, queue)
        loop do
          event = queue.async_pop
          break if event.equal?(TaskBroadcast::DONE)

          if event.is_a?(TaskBroadcast::BroadcastError)
            output.write(sse_error_frame(rpc_id, event.message))
            break
          end
          output.write(sse_frame(rpc_id, event))
        end
      rescue StandardError => e
        # The usual cause is a client that hung up. The task carries on.
        A2A.logger&.debug("SSE stream ended early: #{e.class}: #{e.message}")
      end


      def sse_frame(rpc_id, event)
        "data: #{JsonRpc::Response.success(id: rpc_id, result: encode_event(event))}\n\n"
      end


      def sse_error_frame(rpc_id, message)
        code = JsonRpc::ErrorCode::INTERNAL_ERROR
        "data: #{JsonRpc::Response.error(id: rpc_id, code: code, message: message)}\n\n"
      end


      def encode_event(event)
        hash = Models::StreamResponse.wrap(event).to_h
        protocol_version == Protocol::V0_3 ? Compat::V03::Downgrade.response(hash) : hash
      end


      def safely_close_write(output)
        output.close_write
      rescue StandardError
        nil # already closed by the client
      end
    end
  end
end
