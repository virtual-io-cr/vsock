module VSock::TCP::Providers
  # System TCP provider delegating to Crystal's real `::TCPSocket`,
  # `::TCPServer`, and `::Socket::Addrinfo.resolve`.
  #
  # ```
  # tcp = VSock::TCP::Network.new(VSock::TCP::Providers::System.new)
  # ```
  class System < Provider
    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      socket = ::TCPSocket.new(addr.family)
      begin
        socket.connect(addr, timeout)
        socket
      rescue ex
        socket.close rescue nil
        raise ex
      end
    end

    def bind_client(local_address : ::Socket::IPAddress) : IO
      socket = ::TCPSocket.new(local_address.family)
      begin
        socket.bind(local_address)
        socket
      rescue ex
        socket.close rescue nil
        raise ex
      end
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      client.as(::TCPSocket).connect(addr, timeout)
      client
    end

    # The port may still be in use by lingering connections of an earlier server
    # (`SO_REUSEADDR`), but only with *reuse_port* by another live one.
    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      server = ::TCPServer.new(addr.family)
      begin
        server.reuse_address = true
        server.reuse_port = reuse_port
        server.bind(addr)
        server.listen(backlog)
        server
      rescue ex
        server.close rescue nil
        raise ex
      end
    end

    def accept(listener : IO) : IO
      listener.as(::TCPServer).accept
    end

    def accept?(listener : IO) : IO?
      listener.as(::TCPServer).accept?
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
