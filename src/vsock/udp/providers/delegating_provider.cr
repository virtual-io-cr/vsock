module VSock::UDP::Providers
  # Base class for middleware providers that delegate to an inner provider.
  abstract class DelegatingProvider < Provider
    getter inner : Provider

    def initialize(@inner : Provider)
    end

    # Default implementations delegate to inner provider
    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      @inner.create(family, bind_addr)
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      @inner.send(socket, data, to)
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      @inner.receive(socket, buffer)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      @inner.resolve(hostname)
    end
  end
end
