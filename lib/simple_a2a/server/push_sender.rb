# frozen_string_literal: true

require "digest"
require "ipaddr"
require "jwt"
require "net/http"
require "socket"
require "uri"

module A2A
  module Server
    # Posts task events to webhooks.
    #
    # Webhook URLs come from clients, so by default those that lead to a
    # loopback, link-local or private address are refused (spec 13.2). Pass
    # allow_private_networks: true to deliver inside your own network.
    class PushSender
      TOKEN_HEADER    = "X-A2A-Notification-Token"
      UNROUTED_RANGES = %w[0.0.0.0/8 100.64.0.0/10 ::/128].map { |range| IPAddr.new(range) }.freeze

      def initialize(private_key: nil, key_id: nil, issuer: "simple_a2a", allow_private_networks: false)
        @private_key            = private_key
        @key_id                 = key_id
        @issuer                 = issuer
        @allow_private_networks = allow_private_networks
      end


      # @param event [Models::Task, Models::Message, Models::TaskStatusUpdateEvent,
      #   Models::TaskArtifactUpdateEvent]
      # @return [Boolean] true if the webhook accepted it
      def deliver(config, event)
        return false unless config.is_a?(Models::TaskPushNotificationConfig) && config.valid?

        payload = build_payload(config, event)
        http_post(config.url, payload, build_headers(config, payload))
      rescue StandardError => e
        A2A.logger&.warn("PushSender: delivery failed to #{config.url}: #{e.class}: #{e.message}")
        false
      end

      private

      def build_payload(config, event)
        hash = Models::StreamResponse.wrap(event).to_h
        hash = Compat::V03::Downgrade.response(hash) if config.protocol_version == Protocol::V0_3
        JSON.generate(hash)
      end


      def build_headers(config, payload)
        legacy  = config.protocol_version == Protocol::V0_3
        headers = { "Content-Type" => legacy ? "application/json" : Protocol::MEDIA_TYPE }
        headers[TOKEN_HEADER]    = config.token if config.token
        authorization            = authorization(config.authentication, payload)
        headers["Authorization"] = authorization if authorization
        headers
      end


      # The client's credentials, or for a Bearer scheme without any, a JWT
      # signed with this server's key.
      def authorization(auth, payload)
        return unless auth

        signed      = @private_key && auth.scheme.casecmp?("bearer")
        credentials = auth.credentials || (signed && jwt_token(payload))
        raise ConfigurationError, "no credentials for the #{auth.scheme} scheme" unless credentials

        "#{auth.scheme} #{credentials}"
      end


      def jwt_token(payload)
        claims = {
          iss: @issuer,
          iat: Time.now.to_i,
          exp: Time.now.to_i + 300,
          payload_hash: Digest::SHA256.hexdigest(payload)
        }
        JWT.encode(claims, @private_key, "RS256", { kid: @key_id }.compact)
      end


      def http_post(url, body, headers) # rubocop:disable Naming/PredicateMethod
        uri = URI.parse(url)
        raise ConfigurationError, "webhook URL must be http or https" unless uri.is_a?(URI::HTTP)

        http = Net::HTTP.new(uri.hostname, uri.port, nil)
        # Connect to the address that was checked, whatever DNS says next.
        http.ipaddr       = resolve(uri) unless @allow_private_networks
        http.use_ssl      = uri.scheme == "https"
        http.open_timeout = 5
        http.read_timeout = 10

        request = Net::HTTP::Post.new(uri.request_uri, headers)
        request.body = body
        http.request(request).is_a?(Net::HTTPSuccess)
      end


      def resolve(uri)
        addresses = Addrinfo.getaddrinfo(uri.hostname, uri.port, nil, :STREAM).map(&:ip_address)
        blocked   = addresses.find { |address| private_address?(address) }
        raise ConfigurationError, "webhook address #{blocked} is private" if blocked

        addresses.first
      end


      def private_address?(address)
        ip = IPAddr.new(address.sub(/%.*\z/, "")).native
        ip.private? || ip.loopback? || ip.link_local? || UNROUTED_RANGES.any? { |range| range.include?(ip) }
      end
    end
  end
end
