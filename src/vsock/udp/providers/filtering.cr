require "../../middleware/filtering"

module VSock::UDP::Providers
  # Filtering middleware for UDP operations.
  #
  # Enforces hostname, IP, CIDR, private network, and port rules on `#resolve`,
  # `#create` (bind), `#connect`, `#send`, `#join_group`, and `#set_broadcast`.
  #
  # ```
  # provider = VSock::UDP::Providers::Filtering.new(VSock::UDP::Providers::Memory.new) do |f|
  #   f.block_private_networks!
  #   f.block_port(53)
  # end
  # udp = VSock::UDP::Network.new(provider)
  # ```
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    # Wraps `inner` with an initially empty set of UDP filtering rules.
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

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        check_host!(addr.address)
        check_port!(addr.port)
      end
      super
    end

    def connect(to : ::Socket::IPAddress) : Nil
      check_host!(to.address)
      check_port!(to.port)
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
