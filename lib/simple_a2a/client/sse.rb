# frozen_string_literal: true

module A2A
  module Client
    # Yields Models::Task, Models::Message, Models::TaskStatusUpdateEvent and
    # Models::TaskArtifactUpdateEvent objects. Raises A2A::Error when the server
    # reports an error, before or during the stream.
    class SSE < Base
      # Takes the same arguments as #send_message.
      def send_subscribe(message:, **, &)
        stream("SendStreamingMessage", build_send_params(message, **), &)
      end
      alias stream_message send_subscribe


      # The first event is always the Task as it is now.
      def resubscribe(task_id:, &)
        stream("SubscribeToTask", { "id" => task_id }, &)
      end
      alias subscribe_to_task resubscribe

      private

      def stream(method, params, &)
        body = rpc_body(method, params)
        run_async do |internet|
          headers  = rpc_headers.merge("accept" => "text/event-stream")
          response = internet.post(@url, headers: headers, body: body)
          if response.headers["content-type"].to_s.start_with?("text/event-stream")
            parse_sse_stream(response, &)
          else
            reject_response(response.read)
          end
        end
      end


      # The server answers a request it cannot stream with plain JSON.
      def reject_response(body)
        error = JSON.parse(body.to_s)["error"]
        raise JsonRpc::Response.to_exception(error) if error.is_a?(Hash)

        raise InvalidAgentResponseError, "Expected an event stream"
      rescue JSON::ParserError
        raise InvalidAgentResponseError, "Expected an event stream"
      end


      def parse_sse_stream(response)
        buffer = +""
        response.body.each do |chunk|
          buffer << chunk
          while (match = buffer.match(/\r?\n\r?\n/))
            event  = parse_sse_event(match.pre_match)
            buffer = +match.post_match
            yield event if event
          end
        end
      end


      def parse_sse_event(event_str)
        lines = event_str.lines(chomp: true).select { |line| line.start_with?("data:") }
        return if lines.empty?

        decode_event(JSON.parse(lines.map { |line| line.delete_prefix("data:").strip }.join("\n")))
      rescue JSON::ParserError
        nil
      end


      def decode_event(parsed)
        raise JsonRpc::Response.to_exception(parsed["error"]) if parsed["error"]

        result = parsed["result"] || {}
        result = Compat::V03::Upgrade.response(result) if legacy?
        Models::StreamResponse.from_hash(result).payload
      end
    end
  end
end
