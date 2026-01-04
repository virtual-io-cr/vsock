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
  end
end
