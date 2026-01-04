require "../../middleware/resolver"

module VSock::UDP::Providers
  # Custom DNS resolver middleware.
  class CustomResolver < DelegatingProvider
    include Middleware::ResolverCore

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      resolve_override(hostname) || super
    end
  end
end
