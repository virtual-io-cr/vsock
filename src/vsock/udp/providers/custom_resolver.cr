require "../../middleware/resolver"

# Built-in UDP provider implementations (`System`, `Memory`) and composable
# middleware wrappers (`Filtering`, `Latency`, `Logging`, `CustomResolver`).
module VSock::UDP::Providers
  # Custom DNS resolver middleware for UDP operations.
  #
  # ```
  # provider = VSock::UDP::Providers::CustomResolver.new(VSock::UDP::Providers::Memory.new)
  # provider.map_host("metrics.internal", "10.0.0.5")
  # udp = VSock::UDP::Network.new(provider)
  # ```
  class CustomResolver < DelegatingProvider
    include Middleware::ResolverCore

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      resolve_override(hostname) || super
    end
  end
end
