require "../../middleware/filtering"

module VSock::TCP::Providers
  # Filtering middleware for TCP connections.
  #
  # Enforces hostname, IP, CIDR (with IPv4-mapped IPv6 unwrapping), private
  # network, and port rules on `#resolve`, `#connect`, and `#bind`. A client may be
  # bound to any local address, because that is not where it connects to, but not
  # to a blocked port.
  #
  # ```
  # provider = VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::System.new) do |f|
  #   f.block_private_networks!
  #   f.block_port(25)
  #   f.allow_only_hosts("api.example.com", "203.0.113.0/24")
  # end
  # tcp = VSock::TCP::Network.new(provider)
  # ```
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    # Wraps `inner` with an initially empty set of TCP filtering rules.
    def initialize(inner : Provider)
      super(inner)
    end

    # Wraps `inner` and yields `self` to configure host, CIDR, and port rules.
    def initialize(inner : Provider, & : Filtering ->)
      super(inner)
      yield self
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      check_resolve_hostname!(hostname)
      filter_resolved_addresses!(hostname, super)
    end

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      check_host!(addr.address)
      check_port!(addr.port)
      super
    end

    def bind_client(local_address : ::Socket::IPAddress) : IO
      check_port!(local_address.port)
      @inner.bind_client(local_address)
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      check_host!(addr.address)
      check_port!(addr.port)
      @inner.connect_client(client, addr, timeout)
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      check_host!(addr.address)
      check_port!(addr.port)
      super
    end
  end
end
