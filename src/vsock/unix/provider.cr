module VSock::Unix
  # Abstract provider interface for Unix socket operations.
  # Provider implementations return raw IO handles; wrapper types hold and delegate to them.
  abstract class Provider
    # Connect to Unix socket path, return connected IO handle
    abstract def connect(
      path : String,
      type : ::Socket::Type,
    ) : IO

    # Create socket pair, return two connected IO handles
    abstract def pair(type : ::Socket::Type) : {IO, IO}

    # Bind and listen on path, return listener handle
    abstract def bind(
      path : String,
      type : ::Socket::Type,
      backlog : Int32,
    ) : IO

    # Accept connection from listener, return client IO handle
    abstract def accept(listener : IO) : IO

    # Non-blocking accept from listener, return client IO handle or nil
    def accept?(listener : IO) : IO?
      nil
    end

    # Send DGRAM message to a Unix socket address
    def send(socket : IO, message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      raise ::Socket::Error.new("DGRAM send not supported on this provider")
    end
  end
end
