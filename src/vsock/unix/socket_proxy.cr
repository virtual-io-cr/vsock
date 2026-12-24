module VSock::Unix
  # Static API mirror for UNIXSocket.
  # Composes Provider primitives into Crystal's convenience APIs.
  class SocketProxy
    @provider : Provider

    # Creates a `SocketProxy` backed by `provider`.
    def initialize(@provider : Provider)
    end

    # UNIXSocket.new(path, type) - connect to path
    def new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM) : Socket
      socket = Socket.new(@provider, type: type)
      socket.connect(path.to_s, type)
      socket
    end

    # UNIXSocket.open - convenience with auto-close
    def open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, & : Socket ->) : Nil
      socket = new(path, type)
      begin
        yield socket
      ensure
        socket.close
      end
    end

    # UNIXSocket.pair - create connected socket pair
    def pair(type : ::Socket::Type = ::Socket::Type::STREAM) : {Socket, Socket}
      io1, io2 = @provider.pair(type)
      {Socket.new(@provider, io1, type: type), Socket.new(@provider, io2, type: type)}
    end

    # UNIXSocket.pair with block - auto-close both sockets
    def pair(type : ::Socket::Type = ::Socket::Type::STREAM, & : Socket, Socket ->) : Nil
      socket1, socket2 = pair(type)
      begin
        yield socket1, socket2
      ensure
        socket1.close
        socket2.close
      end
    end
  end
end
