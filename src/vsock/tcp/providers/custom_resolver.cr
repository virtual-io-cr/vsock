require "../../middleware/resolver"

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
