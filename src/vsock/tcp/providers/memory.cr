require "../../memory/gateway"

module VSock::TCP::Providers
  # Memory provider that uses virtual sockets from Gateway.
  # No actual network I/O - useful for testing.
  class Memory < Provider
    @gateway : VSock::Memory::Gateway

    def initialize(@gateway : VSock::Memory::Gateway = VSock::Memory::Gateway.new)
    end

    getter gateway : VSock::Memory::Gateway

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      local_ip = addr.family == ::Socket::Family::INET6 ? "::1" : "127.0.0.1"
      local_port = @gateway.allocate_ephemeral_port
      local_addr = ::Socket::IPAddress.new(local_ip, local_port)
      client_io, _ = @gateway.connect_tcp(addr, timeout: timeout, client_addr: local_addr)
      client_io
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      @gateway.bind_tcp(addr, backlog)
    end

    def accept(listener : IO) : IO
      listener.as(VSock::Memory::Gateway::VirtualTCPListener).accept
    end

    def accept?(listener : IO) : IO?
      listener.as(VSock::Memory::Gateway::VirtualTCPListener).accept?
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      @gateway.resolve(hostname)
    end
  end
end
