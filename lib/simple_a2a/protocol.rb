# frozen_string_literal: true

module A2A
  # Protocol versions are Major.Minor. A patch number never affects
  # compatibility, so it is dropped before versions are compared (spec 3.6).
  module Protocol
    V1_0       = "1.0"
    V0_3       = "0.3"
    LATEST     = V1_0
    SUPPORTED  = [V1_0, V0_3].freeze
    MEDIA_TYPE = "application/a2a+json"

    class << self
      # A request that names no version comes from a 0.3 client (spec 3.6.2).
      #
      # @return [String] one of SUPPORTED
      # @raise [VersionNotSupportedError]
      def negotiate(requested)
        version = major_minor(requested)
        return V0_3 if version.empty?
        return version if SUPPORTED.include?(version)

        raise VersionNotSupportedError.new(
          "Unsupported A2A version: #{requested}",
          metadata: { "supportedVersions" => SUPPORTED.join(",") }
        )
      end


      def major_minor(version)
        version.to_s.strip.split(".").first(2).join(".")
      end


      # ISO 8601, UTC, millisecond precision (spec 5.6.1).
      def timestamp(time = Time.now)
        time.getutc.iso8601(3)
      end
    end
  end
end
