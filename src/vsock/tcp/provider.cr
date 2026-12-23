module VSock::TCP
  # Abstract provider interface for TCP operations.
  # Provider implementations return raw IO handles; wrapper types hold and delegate to them.
  abstract class Provider
    # Connect to address, return connected IO handle
    abstract def connect(
      addr : ::Socket::IPAddress,
      timeout : Time::Span?,
    ) : IO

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
