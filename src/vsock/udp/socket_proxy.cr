module VSock::UDP
  # Static API mirror for UDPSocket.
  # Composes Provider primitives into Crystal's convenience APIs.
  class SocketProxy
    @provider : Provider

    # Creates a `SocketProxy` backed by `provider`.
    def initialize(@provider : Provider)
    end

    # UDPSocket.new(family) - create unbound socket
    def new(family : ::Socket::Family = ::Socket::Family::INET) : Socket
      Socket.new(@provider, family)
    end

    # Convenience method to create and bind in one step
    def new(host : String, port : Int32) : Socket
      socket = Socket.new(@provider)
      socket.bind(host, port)
      socket
    end

    # UDPSocket.open - convenience with auto-close
    def open(family : ::Socket::Family = ::Socket::Family::INET, & : Socket ->) : Nil
      socket = new(family)
      begin
        yield socket
      ensure
        socket.close
      end
    end
  end
end
