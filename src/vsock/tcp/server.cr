module VSock::TCP
  # Virtual TCP server wrapper.
  # Wraps a raw listener IO handle from the provider.
  class Server
    @provider : Provider
    @listener : IO?
    @local_addr : ::Socket::IPAddress?

    # Internal constructor - used by ServerProxy
    protected def initialize(@provider : Provider, @listener : IO? = nil,
                             @local_addr : ::Socket::IPAddress? = nil)
    end

    # Deferred bind - delegates to provider
    def bind(addr : ::Socket::IPAddress, backlog : Int32 = ::Socket::SOMAXCONN,
             reuse_port : Bool = false) : Nil
      raise ::Socket::Error.new("Already bound") if @listener
      @listener = @provider.bind(addr, backlog, reuse_port)
      @local_addr = addr
    end

    # Accept a connection, returns a Socket
    def accept : Socket
      listener = @listener || raise ::Socket::Error.new("Not listening")
      client_io = @provider.accept(listener)

      local_addr = local_address
      remote_addr = if client_io.responds_to?(:remote_addr)
                      client_io.remote_addr
                    else
                      nil
                    end

      Socket.new(@provider, client_io, local_addr, remote_addr || ::Socket::IPAddress.new("0.0.0.0", 0))
    end

    # Non-blocking accept
    def accept? : Socket?
      accept
    rescue
      nil
    end

    # Accept with block
    def accept(& : Socket ->) : Nil
      socket = accept
      begin
        yield socket
      ensure
        socket.close
      end
    end

    # Non-blocking accept with block
    def accept?(& : Socket ->) : Nil
      if socket = accept?
        begin
          yield socket
        ensure
          socket.close
        end
      end
    end

    def local_address : ::Socket::IPAddress
      if listener = @listener.as?(::TCPServer)
        listener.local_address
      else
        @local_addr || raise ::Socket::Error.new("Not bound")
      end
    end

    def close : Nil
      @listener.try &.close
      @listener = nil
    end

    def closed? : Bool
      @listener.nil? || (@listener.try(&.closed?) || false)
    end
  end
end
