module VSock::UDP::Providers
  # Base class for middleware providers that delegate to an inner provider.
  abstract class DelegatingProvider < Provider
    # Wrapped inner UDP provider to which operations are delegated.
    getter inner : Provider

    # Creates a delegating UDP middleware wrapping `inner`.
    def initialize(@inner : Provider)
    end

    # Default implementations delegate to inner provider
    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      @inner.create(family, bind_addr)
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      @inner.send(socket, data, to)
    end

    def connect(to : ::Socket::IPAddress) : Nil
      @inner.connect(to)
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      @inner.receive(socket, buffer)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      @inner.resolve(hostname)
    end

    def join_group(socket : IO?, address : ::Socket::IPAddress) : Nil
      @inner.join_group(socket, address)
    end

    def set_broadcast(socket : IO?, val : Bool) : Bool
      @inner.set_broadcast(socket, val)
    end
  end
end
