require "../../middleware/resolver"

module VSock::TCP::Providers
  # Custom resolver middleware for TCP connections.
  # Overrides DNS resolution with custom mappings.
  class CustomResolver < DelegatingProvider
    include Middleware::ResolverCore

    def initialize(inner : Provider)
      super(inner)
    end

    def initialize(inner : Provider, & : CustomResolver ->)
      super(inner)
      yield self
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      resolve_override(hostname) || super
    end
  end
end
