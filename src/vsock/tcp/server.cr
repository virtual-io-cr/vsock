module VSock::TCP
  # Virtual TCP server wrapper.
  # Wraps a raw listener IO handle from the provider.
  class Server
    @provider : Provider
    @listener : IO?
    @local_addr : ::Socket::IPAddress?
    @closed = Atomic(Bool).new(false)

    # Internal constructor - used by ServerProxy
    protected def initialize(@provider : Provider, @listener : IO? = nil,
                             @local_addr : ::Socket::IPAddress? = nil)
    end

    # Deferred bind - delegates to provider
    def bind(addr : ::Socket::IPAddress, backlog : Int32 = ::Socket::SOMAXCONN,
             reuse_port : Bool = false) : Nil
      raise IO::Error.new("Server is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already bound") if @listener
      listener = @provider.bind(addr, backlog, reuse_port)
      @listener = listener
      @local_addr = extract_local_address(listener, addr)
    end

    # Accept a connection, returns a Socket
    def accept : Socket
      raise IO::Error.new("Server is closed") if @closed.get(:acquire)
      listener = @listener || raise ::Socket::Error.new("Not listening")
      client_io = @provider.accept(listener)
      wrap_accepted(client_io)
    end

    # Non-blocking accept
    def accept? : Socket?
      return nil if @closed.get(:acquire)
      listener = @listener || raise ::Socket::Error.new("Not listening")
      client_io = @provider.accept?(listener)
      return nil unless client_io
      wrap_accepted(client_io)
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
      if listener = @listener
        if tcp = listener.as?(::TCPServer)
          return tcp.local_address
        elsif virt = listener.as?(VSock::Memory::Gateway::VirtualTCPListener)
          return virt.address
        end
      end
      @local_addr || raise ::Socket::Error.new("Not bound")
    end

    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @listener.try &.close
      @listener = nil
    end

    def closed? : Bool
      @closed.get(:acquire) || (@listener.try(&.closed?) || false)
    end

    private def extract_local_address(listener : IO, fallback : ::Socket::IPAddress) : ::Socket::IPAddress
      if tcp = listener.as?(::TCPServer)
        tcp.local_address
      elsif virt = listener.as?(VSock::Memory::Gateway::VirtualTCPListener)
        virt.address
      else
        fallback
      end
    end

    private def wrap_accepted(client_io : IO) : Socket
      local_addr = local_address
      remote_addr = if tcp = client_io.as?(::TCPSocket)
                      tcp.remote_address
                    elsif linked = client_io.as?(VSock::Memory::LinkedSocket)
                      linked.remote_addr
                    elsif client_io.responds_to?(:remote_addr)
                      client_io.remote_addr
                    else
                      nil
                    end

      Socket.new(@provider, client_io, local_addr, remote_addr || ::Socket::IPAddress.new("0.0.0.0", 0))
    end
  end
end
