module VSock::TCP::Providers
  # System provider that uses real Crystal sockets.
  # Returns raw IO handles from the actual network stack.
  class System < Provider
    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      socket = ::TCPSocket.new(addr.family)
      socket.connect(addr, timeout)
      socket
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      server = ::TCPServer.new(addr.family)
      server.reuse_port = reuse_port
      server.bind(addr)
      server.listen(backlog)
      server
    end

    def accept(listener : IO) : IO
      listener.as(::TCPServer).accept
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      ::Socket::Addrinfo.resolve(
        hostname,
        service: nil,
        family: ::Socket::Family::UNSPEC,
        type: ::Socket::Type::STREAM
      ).map(&.ip_address)
    rescue ::Socket::Error
      [] of ::Socket::IPAddress
    end
  end
end
