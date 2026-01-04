module VSock::UDP
  # Abstract provider interface for UDP operations.
  # Provider implementations return raw IO handles; wrapper types hold and delegate to them.
  abstract class Provider
    # Create socket (optionally bound), return IO handle
    abstract def create(
      family : ::Socket::Family,
      bind_addr : ::Socket::IPAddress?,
    ) : IO

    # Send datagram through socket
    abstract def send(
      socket : IO,
      data : Bytes,
      to : ::Socket::IPAddress,
    ) : Int32

    # Receive datagram from socket
    abstract def receive(
      socket : IO,
      buffer : Bytes,
    ) : {Int32, ::Socket::IPAddress}

    # DNS resolution
    abstract def resolve(hostname : String) : Array(::Socket::IPAddress)
  end
end
