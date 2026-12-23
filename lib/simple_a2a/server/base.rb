# frozen_string_literal: true

module A2A
  module Server
    class Base
      attr_reader :agent_card, :extended_agent_card, :executor, :storage, :push_sender

      def initialize(
        agent_card:,
        executor:,
        storage:             Storage::Memory.new,
        push_sender:         nil,
        push_config_store:   nil,
        extended_agent_card: nil,
        host:                "localhost",
        port:                9292
      )
        @agent_card          = agent_card
        @extended_agent_card = extended_agent_card
        @executor            = executor
        @storage             = storage
        @push_sender         = push_sender
        @push_config_store   = push_config_store
        @host                = host
        @port                = port
      end


      def rack_app
        App.build(
          agent_card: @agent_card,
          extended_agent_card: @extended_agent_card,
          storage: @storage,
          executor: @executor,
          push_sender: @push_sender,
          push_config_store: @push_config_store
        )
      end


      def run
        FalconRunner.new(rack_app, host: @host, port: @port).run
      end
    end
  end
end
