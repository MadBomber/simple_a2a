# frozen_string_literal: true

module A2A
  module Models
    # Exactly one of the scheme attributes is set. Use the factory methods:
    #
    #   SecurityScheme.http(scheme: "bearer", bearer_format: "JWT")
    #   SecurityScheme.api_key(location: "header", name: "X-Api-Key")
    class SecurityScheme < Base
      class APIKey < Base
        attribute :description
        attribute :location, required: true
        attribute :name,     required: true
      end


      class HTTPAuth < Base
        attribute :description
        attribute :scheme, required: true
        attribute :bearer_format
      end


      class OAuth2 < Base
        attribute :description
        attribute :flows, required: true
        attribute :oauth2_metadata_url
      end


      class OpenIdConnect < Base
        attribute :description
        attribute :open_id_connect_url, required: true
      end


      class MutualTLS < Base
        attribute :description
      end

      attribute :api_key_security_scheme,         type: APIKey
      attribute :http_auth_security_scheme,       type: HTTPAuth
      attribute :oauth2_security_scheme,          type: OAuth2
      attribute :open_id_connect_security_scheme, type: OpenIdConnect
      attribute :mtls_security_scheme,            type: MutualTLS

      def self.api_key(**)         = new(api_key_security_scheme: APIKey.new(**))
      def self.http(**)            = new(http_auth_security_scheme: HTTPAuth.new(**))
      def self.oauth2(**)          = new(oauth2_security_scheme: OAuth2.new(**))
      def self.open_id_connect(**) = new(open_id_connect_security_scheme: OpenIdConnect.new(**))
      def self.mutual_tls(**)      = new(mtls_security_scheme: MutualTLS.new(**))


      # The one scheme that is set.
      def details
        self.class.attributes.keys.filter_map { |name| send(name) }.first
      end


      def valid?
        set = self.class.attributes.keys.filter_map { |name| send(name) }
        set.one? && set.first.valid?
      end
    end
  end
end
