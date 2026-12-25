module VSock::TCP::Providers
  # Abstract base class for middleware providers.
  # Delegates all operations to @inner by default.
  # Subclasses override only the methods they need to intercept. The exception is
  # `#bind_client` and `#connect_client`: a subclass has to override these to
  # allow bound clients, so that none can get past what it does in `#connect`.
  abstract class DelegatingProvider < Provider
    # Wrapped inner TCP provider to which operations are delegated.
    getter inner : Provider

    # Creates a delegating TCP middleware wrapping `inner`.
    def initialize(@inner : Provider)
    end

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      @inner.connect(addr, timeout)
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      @inner.bind(addr, backlog, reuse_port)
    end

    def accept(listener : IO) : IO
      @inner.accept(listener)
    end

    def accept?(listener : IO) : IO?
      @inner.accept?(listener)
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      @inner.resolve(hostname)
    end
  end
end
