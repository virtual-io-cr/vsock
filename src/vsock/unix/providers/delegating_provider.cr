# Built-in Unix domain socket provider implementations (`System`, `Memory`) and
# composable middleware wrappers (`Filtering`, `Latency`, `Logging`).
module VSock::Unix::Providers
  # Base class for middleware providers that delegate to an inner provider.
  abstract class DelegatingProvider < Provider
    # Wrapped inner Unix provider to which operations are delegated.
    getter inner : Provider

    # Creates a delegating Unix middleware wrapping `inner`.
    def initialize(@inner : Provider)
    end

    # Default implementations delegate to inner provider
    def connect(path : String, type : ::Socket::Type) : IO
      @inner.connect(path, type)
    end

    def pair(type : ::Socket::Type) : {IO, IO}
      @inner.pair(type)
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      @inner.bind(path, type, backlog)
    end

    def accept(listener : IO) : IO
      @inner.accept(listener)
    end

    def accept?(listener : IO) : IO?
      @inner.accept?(listener)
    end

    def send(socket : IO, message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      @inner.send(socket, message, to: addr)
    end
  end
end
