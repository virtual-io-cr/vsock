require "../../middleware/filtering"

module VSock::TCP::Providers
  # Filtering middleware for TCP connections.
  # Enforces hostname/IP/CIDR/port rules on resolve, connect, and bind.
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    def initialize(inner : Provider)
      super(inner)
    end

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

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      check_host!(addr.address)
      check_port!(addr.port)
      super
    end
  end
end
