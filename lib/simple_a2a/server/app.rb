# frozen_string_literal: true

require "roda"
require "protocol/http/body/writable"

module A2A
  module Server
    # JSON-RPC binding of the A2A protocol. Requests are handled as A2A 1.0;
    # those of 0.3 clients are translated on the way in and out.
    class App < Roda
      DISPATCH_TABLE = {
        "SendMessage" => :handle_send,
        "GetTask" => :handle_get,
        "ListTasks" => :handle_list,
        "CancelTask" => :handle_cancel,
        "CreateTaskPushNotificationConfig" => :handle_push_create,
        "GetTaskPushNotificationConfig" => :handle_push_get,
        "ListTaskPushNotificationConfigs" => :handle_push_list,
        "DeleteTaskPushNotificationConfig" => :handle_push_delete,
        "GetExtendedAgentCard" => :handle_extended_card
      }.freeze

      SSE_DISPATCH_TABLE = {
        "SendStreamingMessage" => :handle_send_stream,
        "SubscribeToTask" => :handle_subscribe
      }.freeze

      JSON_HEADERS = { "Content-Type" => "application/json" }.freeze
      SSE_HEADERS  = {
        "Content-Type" => "text/event-stream",
        "Cache-Control" => "no-cache",
        "X-Accel-Buffering" => "no"
      }.freeze

      plugin :halt
      plugin :all_verbs

      include CardHandlers
      include TaskHandlers
      include SseHandlers
      include PushHandlers

      class << self
        attr_reader :agent_card, :extended_agent_card, :storage, :executor, :broadcast_registry,
                    :push_sender, :push_config_store, :runner

        # A Rack app for one agent. Each has its own subclass, because the
        # configuration lives on the class.
        def build(**)
          klass = Class.new(self)
          klass.configure(**)
          klass.freeze.app
        end


        # @param extended_agent_card [Models::AgentCard, #call, nil] a callable
        #   is given the Rack env and returns the card for that client
        def configure(agent_card:, executor:, storage: nil, broadcast_registry: nil, push_sender: nil,
                      push_config_store: nil, extended_agent_card: nil)
          @agent_card          = agent_card
          @extended_agent_card = extended_agent_card
          @storage             = storage || Storage::Memory.new
          @executor            = executor
          @broadcast_registry  = broadcast_registry || BroadcastRegistry.new
          @push_sender         = push_sender
          @push_config_store   = push_config_store || PushConfigStore.new
          @runner              = TaskRunner.new(storage: @storage, executor: @executor,
                                                registry: @broadcast_registry, notifier: build_notifier)
        end

        private

        def build_notifier
          @push_sender && PushNotifier.new(sender: @push_sender, store: @push_config_store)
        end
      end

      route do |r|
        r.get("agentCard") { card_response(r) } # path used before 0.4
        r.on(".well-known") { r.get("agent-card.json") { card_response(r) } }

        r.post do
          body = handle_rpc(r.body.read)
          r.halt([200, SSE_HEADERS.dup, body]) unless body.is_a?(String)

          response["Content-Type"] = "application/json"
          body
        end
      end

      private

      # The version negotiated for this request, one of Protocol::SUPPORTED.
      attr_reader :protocol_version

      def card_response(request)
        negotiate_version
        serve_agent_card(request)
      rescue VersionNotSupportedError => e
        request.halt([400, JSON_HEADERS.dup, [JsonRpc::Response.from_error(id: nil, error: e)]])
      end


      def negotiate_version
        requested = request.env["HTTP_A2A_VERSION"] || request.GET["A2A-Version"]
        @protocol_version = Protocol.negotiate(requested)
      end


      # @return [String, ::Protocol::HTTP::Body::Writable] a JSON-RPC response,
      #   or the body of an event stream
      def handle_rpc(body)
        rpc_req = JsonRpc::Request.parse(body)
        negotiate_version
        dispatch(rpc_req)
      rescue StandardError => e
        JsonRpc::Response.from_error(id: rpc_req&.id, error: e)
      end


      def dispatch(rpc_req)
        method = canonical_method(rpc_req.method)
        stream = SSE_DISPATCH_TABLE[method]
        return method_not_found(rpc_req) unless stream || DISPATCH_TABLE.key?(method)

        check_extensions!
        params = canonical_params(method, rpc_req.params)
        return send(stream, rpc_req, params) if stream

        result = send(DISPATCH_TABLE[method], params)
        result = Compat::V03::Downgrade.result(method, result) if protocol_version == Protocol::V0_3
        JsonRpc::Response.success(id: rpc_req.id, result: result)
      end


      def canonical_method(name)
        protocol_version == Protocol::V0_3 ? Compat::V03::METHODS[name] : name
      end


      def canonical_params(method, params)
        params ||= {}
        raise JsonRpc::InvalidParamsError, "params must be an object" unless params.is_a?(Hash)

        protocol_version == Protocol::V0_3 ? Compat::V03::Upgrade.params(method, params) : params
      rescue NoMethodError, TypeError
        raise JsonRpc::InvalidParamsError, "params do not match the A2A #{Protocol::V0_3} schema"
      end


      def method_not_found(rpc_req)
        JsonRpc::Response.error(
          id: rpc_req.id,
          code: JsonRpc::ErrorCode::METHOD_NOT_FOUND,
          message: "Method not found: #{rpc_req.method} (A2A version #{protocol_version}; " \
                   "set the A2A-Version header to use another)"
        )
      end


      def check_extensions!
        required = self.class.agent_card&.capabilities&.required_extension_uris || []
        missing  = required - request.env["HTTP_A2A_EXTENSIONS"].to_s.split(",").map(&:strip)
        return if missing.empty?

        raise ExtensionSupportRequiredError, "This agent requires support for: #{missing.join(", ")}"
      end
    end
  end
end
