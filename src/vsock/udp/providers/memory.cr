require "../../memory/gateway"

module VSock::UDP::Providers
  # In-memory UDP provider routing datagrams through `VSock::Memory::Gateway`
  # with no OS network I/O.
  #
  # ```
  # gateway = VSock::Memory::Gateway.new
  # udp = VSock::UDP::Network.new(VSock::UDP::Providers::Memory.new(gateway))
  # ```
  class Memory < Provider
    @gateway : VSock::Memory::Gateway

    # Creates an in-memory UDP provider backed by `gateway` (or a new isolated gateway).
    def initialize(@gateway : VSock::Memory::Gateway = VSock::Memory::Gateway.new)
    end

    # Returns the `VSock::Memory::Gateway` routing virtual UDP datagrams for this provider.
    getter gateway : VSock::Memory::Gateway

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        @gateway.bind_udp(addr)
      else
        # Auto-bind atomically via bind_udp with port 0
        ip = family == ::Socket::Family::INET6 ? "::1" : "127.0.0.1"
        @gateway.bind_udp(::Socket::IPAddress.new(ip, 0))
      end
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      socket.as(VSock::Memory::Gateway::VirtualUDPSocket).send_to(data, to)
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      socket.as(VSock::Memory::Gateway::VirtualUDPSocket).receive_from(buffer)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      @gateway.resolve(hostname)
    end
  end
end
