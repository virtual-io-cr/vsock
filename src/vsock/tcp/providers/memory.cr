require "../../memory/gateway"

module VSock::TCP::Providers
  # In-memory TCP provider backed by `VSock::Memory::Gateway`.
  #
  # Routes TCP connections through cross-connected `LinkedSocket` ring buffers
  # with zero real network I/O.
  #
  # ```
  # gateway = VSock::Memory::Gateway.new
  # provider = VSock::TCP::Providers::Memory.new(gateway)
  # tcp = VSock::TCP::Network.new(provider)
  # ```
  class Memory < Provider
    @gateway : VSock::Memory::Gateway

    # Creates an in-memory TCP provider backed by `gateway` (or a new isolated gateway).
    def initialize(@gateway : VSock::Memory::Gateway = VSock::Memory::Gateway.new)
    end

    # Returns the `VSock::Memory::Gateway` routing virtual TCP connections for this provider.
    getter gateway : VSock::Memory::Gateway

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      local_ip = addr.family == ::Socket::Family::INET6 ? "::1" : "127.0.0.1"
      local_port = @gateway.allocate_ephemeral_port
      local_addr = ::Socket::IPAddress.new(local_ip, local_port)
      client_io, _ = @gateway.connect_tcp(addr, timeout: timeout, client_addr: local_addr)
      client_io
    end

    def bind_client(local_address : ::Socket::IPAddress) : IO
      @gateway.bind_tcp_client(local_address)
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      client.as(VSock::Memory::VirtualTCPClient).connect(addr, timeout)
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
