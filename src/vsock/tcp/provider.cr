module VSock::TCP
  # Abstract provider interface for TCP operations.
  # Provider implementations return raw IO handles; wrapper types hold and delegate to them.
  abstract class Provider
    # Connect to address, return connected IO handle
    abstract def connect(
      addr : ::Socket::IPAddress,
      timeout : Time::Span?,
    ) : IO

    # Bind a client socket to `local_address` before it is connected, return a
    # handle for `#connect_client`. Port 0 lets the provider choose the port.
    #
    # Providers which cannot do this raise `NotImplementedError`, the default.
    # That is so for middleware too: were a bound client passed on to the inner
    # provider, it would get past middleware that only knows `#connect`.
    def bind_client(local_address : ::Socket::IPAddress) : IO
      raise NotImplementedError.new("#{self.class} cannot bind a client to a local address")
    end

    # Connect a `client` handle returned by `#bind_client`, return connected IO
    # handle. If this fails, the client stays bound and must still be closed.
    def connect_client(
      client : IO,
      addr : ::Socket::IPAddress,
      timeout : Time::Span?,
    ) : IO
      raise NotImplementedError.new("#{self.class} cannot connect a bound client")
    end

    # Bind and listen, return listener handle (for accept)
    abstract def bind(
      addr : ::Socket::IPAddress,
      backlog : Int32,
      reuse_port : Bool,
    ) : IO

    # Accept connection from listener, return client IO handle
    abstract def accept(listener : IO) : IO

    # Non-blocking accept from listener, return client IO handle or nil
    def accept?(listener : IO) : IO?
      nil
    end

    # DNS resolution
    abstract def resolve(hostname : String) : Array(::Socket::IPAddress)
  end
end
