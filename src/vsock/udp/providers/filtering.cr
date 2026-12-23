require "../../middleware/filtering"

module VSock::UDP::Providers
  # Filtering middleware for blocking hosts/IPs/CIDRs/ports on UDP operations.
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

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        check_host!(addr.address)
        check_port!(addr.port)
      end
      super
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      check_host!(to.address)
      check_port!(to.port)
      super
    end

    def join_group(socket : IO?, address : ::Socket::IPAddress) : Nil
      check_host!(address.address)
      check_port!(address.port) if address.port > 0
      super
    end

    def set_broadcast(socket : IO?, val : Bool) : Bool
      if val
        check_host!("255.255.255.255")
      end
      super
    end
  end
end
