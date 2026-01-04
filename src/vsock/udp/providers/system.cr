module VSock::UDP::Providers
  # System provider that uses real Crystal sockets.
  class System < Provider
    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      socket = ::UDPSocket.new(family)
      if addr = bind_addr
        socket.bind(addr)
      end
      socket
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      socket.as(::UDPSocket).send(data, to)
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      socket.as(::UDPSocket).receive(buffer)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      ::Socket::Addrinfo.resolve(hostname, nil, ::Socket::Family::UNSPEC, ::Socket::Type::DGRAM)
        .map(&.ip_address)
    end
  end
end
