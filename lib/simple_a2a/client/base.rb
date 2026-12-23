# frozen_string_literal: true

require "async"
require "async/http/internet"

module A2A
  module Client
    # Speaks A2A 1.0 by default. Pass protocol_version: "0.3" for a server that
    # has not moved on; there is no automatic fallback, because it would lose
    # features silently (spec 3.6.3).
    class Base
      CARD_PATH = ".well-known/agent-card.json"

      attr_reader :protocol_version

      # @param extensions [Array<String>] URIs of the extensions this client
      #   supports
      def initialize(url:, headers: {}, protocol_version: Protocol::LATEST, extensions: [])
        @url              = url
        @headers          = headers
        @protocol_version = Protocol.negotiate(protocol_version)
        @extensions       = extensions
      end


      def agent_card
        card = JSON.parse(http_get(CARD_PATH))
        Models::AgentCard.from_hash(Compat::V03::Card.upgrade(card))
      end


      # The card for authenticated clients.
      def extended_agent_card
        Models::AgentCard.from_hash(rpc_call("GetExtendedAgentCard", {}))
      end


      # @param message [Models::Message, Hash]
      # @param task_id [String, nil] continue this task
      # @param context_id [String, nil] conversation the message belongs to
      # @param configuration [Models::SendMessageConfiguration, Hash, nil]
      # @param metadata [Hash, nil]
      # @return [Models::Task, Models::Message] a Message when the agent
      #   answered without creating a task
      def send_message(message:, **)
        result = rpc_call("SendMessage", build_send_params(message, **))
        Models::StreamResponse.from_hash(result).payload or
          raise InvalidAgentResponseError, "Response holds neither a task nor a message"
      end
      alias send_task send_message


      def get_task(task_id, history_length: nil)
        params = { "id" => task_id, "historyLength" => history_length }.compact
        Models::Task.from_hash(rpc_call("GetTask", params))
      end


      # @return [Models::TaskList] one page, newest first. Pass its
      #   next_page_token as page_token to get the next.
      def list_tasks(context_id: nil, status: nil, page_size: nil, page_token: nil, history_length: nil,
                     status_timestamp_after: nil, include_artifacts: nil)
        after  = status_timestamp_after
        after  = Protocol.timestamp(after) if after.is_a?(Time)
        params = { "contextId" => context_id, "status" => status, "pageSize" => page_size,
                   "pageToken" => page_token, "historyLength" => history_length,
                   "statusTimestampAfter" => after, "includeArtifacts" => include_artifacts }.compact
        Models::TaskList.from_hash(rpc_call("ListTasks", params))
      end


      def cancel_task(task_id, metadata: nil)
        params = { "id" => task_id, "metadata" => metadata }.compact
        Models::Task.from_hash(rpc_call("CancelTask", params))
      end


      # @param config [Models::TaskPushNotificationConfig, Hash]
      def create_push_config(task_id, config)
        params = { "taskId" => task_id }.merge(config.to_h.compact)
        push_config(rpc_call("CreateTaskPushNotificationConfig", params))
      end


      def get_push_config(task_id, config_id)
        push_config(rpc_call("GetTaskPushNotificationConfig", { "taskId" => task_id, "id" => config_id }))
      end


      def list_push_configs(task_id)
        result = rpc_call("ListTaskPushNotificationConfigs", { "taskId" => task_id })
        (result["configs"] || []).map { |config| push_config(config) }
      end


      def delete_push_config(task_id, config_id)
        rpc_call("DeleteTaskPushNotificationConfig", { "taskId" => task_id, "id" => config_id })
        nil
      end

      private

      def legacy? = protocol_version == Protocol::V0_3


      def push_config(hash)
        Models::TaskPushNotificationConfig.from_hash(hash)
      end


      def rpc_call(method, params)
        parsed = JSON.parse(http_post(rpc_body(method, params)))
        raise JsonRpc::Response.to_exception(parsed["error"]) if parsed["error"]

        result = parsed["result"]
        legacy? ? Compat::V03::Upgrade.result(method, result) : result
      end


      def rpc_body(method, params)
        if legacy?
          params = Compat::V03::Downgrade.params(method, params)
          method = Compat::V03::Downgrade.method_name(method)
        end
        JSON.generate({ "jsonrpc" => "2.0", "id" => SecureRandom.uuid,
                        "method" => method, "params" => params })
      end


      def http_post(body)
        run_async do |internet|
          internet.post(@url, headers: rpc_headers, body: body).read
        end
      end


      def http_get(path)
        url = [@url.chomp("/"), path].join("/")
        run_async do |internet|
          internet.get(url, headers: protocol_headers).read
        end
      end


      def run_async(&)
        if Async::Task.current?
          with_internet(&)
        else
          Async { with_internet(&) }.wait
        end
      end


      def with_internet
        internet = Async::HTTP::Internet.new
        yield internet
      ensure
        internet&.close
      end


      def rpc_headers
        { "content-type" => "application/json" }.merge(protocol_headers)
      end


      def protocol_headers
        headers = { "a2a-version" => protocol_version }
        headers["a2a-extensions"] = @extensions.join(",") if @extensions.any?
        headers.merge(@headers.to_h { |name, value| [name.to_s, value.to_s] })
      end


      def build_send_params(message, task_id: nil, context_id: nil, configuration: nil, metadata: nil)
        ids = { "taskId" => task_id, "contextId" => context_id }.compact
        { "message" => message.to_h.merge(ids),
          "configuration" => configuration&.to_h,
          "metadata" => metadata }.compact
      end
    end
  end
end
