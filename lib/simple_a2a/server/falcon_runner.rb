# frozen_string_literal: true

require "falcon"
require "async"
require "async/http/endpoint"

module A2A
  module Server
    class FalconRunner
      DEFAULT_HOST = "localhost"
      DEFAULT_PORT = 9292

      def initialize(app, host: DEFAULT_HOST, port: DEFAULT_PORT)
        @app  = app
        @host = host
        @port = port
      end


      # Falcon's response cache is off: it can label an uncompressed copy of
      # the agent card as gzip.
      def self.middleware(app) = Falcon::Server.middleware(app, cache: false)


      def run
        endpoint = Async::HTTP::Endpoint.parse("http://#{@host}:#{@port}")
        server   = Falcon::Server.new(self.class.middleware(@app), endpoint)

        Async do
          server.run
        end
      rescue Interrupt
        # Ctrl-C — clean shutdown, no backtrace needed
      end
    end
  end
end
