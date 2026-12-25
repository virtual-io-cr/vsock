require "../../middleware/resolver"

# Built-in TCP provider implementations (`System`, `Memory`) and composable
# middleware wrappers (`Filtering`, `Latency`, `Logging`, `CustomResolver`).
module VSock::TCP::Providers
  # Custom DNS resolver middleware for TCP connections.
  #
  # Overrides DNS lookups for mapped hostnames before falling back to the
  # inner provider.
  #
  # ```
  # provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::System.new) do |r|
  #   r.map_host("api.internal", "10.0.0.1")
  # end
  # tcp = VSock::TCP::Network.new(provider)
  # ```
  class CustomResolver < DelegatingProvider
    include Middleware::ResolverCore

    # Wraps `inner` with an initially empty custom host mapping table.
    def initialize(inner : Provider)
      super(inner)
    end

    # Wraps `inner` and yields `self` to configure host mappings.
    def initialize(inner : Provider, & : CustomResolver ->)
      super(inner)
      yield self
    end

    def bind_client(local_address : ::Socket::IPAddress) : IO
      @inner.bind_client(local_address)
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      @inner.connect_client(client, addr, timeout)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      resolve_override(hostname) || super
    end
  end
end
