# frozen_string_literal: true

module A2A
  module Models
    # Sent to a webhook as "Authorization: <scheme> <credentials>".
    class AuthenticationInfo < Base
      attribute :scheme, required: true
      attribute :credentials
    end
  end
end
