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

    # Called before a socket gets *to* as the address for `UDP::Socket#send` without
    # one. Filtering middleware can refuse it here. Sends nothing.
    def connect(to : ::Socket::IPAddress) : Nil
    end

    # Receive datagram from socket
    abstract def receive(
      socket : IO,
      buffer : Bytes,
    ) : {Int32, ::Socket::IPAddress}

    # DNS resolution
    abstract def resolve(hostname : String) : Array(::Socket::IPAddress)

    # Join a multicast group (can be intercepted by filtering middleware)
    def join_group(socket : IO?, address : ::Socket::IPAddress) : Nil
      socket.as?(::UDPSocket).try(&.join_group(address))
    end

    # Enable or disable broadcast (can be intercepted by filtering middleware)
    def set_broadcast(socket : IO?, val : Bool) : Bool
      socket.as?(::UDPSocket).try(&.broadcast=(val))
      val
    end
  end
end
