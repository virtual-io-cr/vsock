require "../../memory/gateway"

module VSock::UDP::Providers
  # In-memory provider for testing (no actual network I/O).
  class Memory < Provider
    @gateway : VSock::Memory::Gateway

    def initialize(@gateway : VSock::Memory::Gateway = VSock::Memory::Gateway.new)
    end

    getter gateway : VSock::Memory::Gateway

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        @gateway.bind_udp(addr)
      else
        # Auto-bind to ephemeral port
        port = @gateway.allocate_ephemeral_port
        addr = ::Socket::IPAddress.new("127.0.0.1", port)
        @gateway.bind_udp(addr)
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
