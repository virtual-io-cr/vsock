module VSock::UDP::Providers
  # System UDP provider delegating to Crystal's real `::UDPSocket` and
  # `::Socket::Addrinfo.resolve`.
  #
  # ```
  # udp = VSock::UDP::Network.new(VSock::UDP::Providers::System.new)
  # ```
  class System < Provider
    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      socket = ::UDPSocket.new(family)
      begin
        if addr = bind_addr
          socket.bind(addr)
        end
        socket
      rescue ex
        socket.close rescue nil
        raise ex
      end
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      socket.as(::UDPSocket).send(data, to)
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      socket.as(::UDPSocket).receive(buffer)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      ::Socket::Addrinfo.resolve(
        hostname,
        service: nil,
        family: ::Socket::Family::UNSPEC,
        type: ::Socket::Type::DGRAM
      ).map(&.ip_address)
    rescue ::Socket::Error
      [] of ::Socket::IPAddress
    end
  end
end
