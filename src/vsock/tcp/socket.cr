module VSock::TCP
  # Virtual TCP socket wrapper implementing `IO` with API parity to `::TCPSocket`.
  #
  # Wraps a raw `IO` handle returned by a `VSock::TCP::Provider`, supporting
  # deferred `#connect`, timeouts (`#read_timeout`, `#write_timeout`), half-close
  # (`#close_read`, `#close_write`), and TCP socket options.
  #
  # ```
  # tcp = VSock::TCP.memory
  # server = tcp.server.new("127.0.0.1", 0)
  # tcp.socket.open("127.0.0.1", server.local_address.port) do |client|
  #   peer = server.accept
  #   client.puts "hello"
  #   peer.gets # => "hello"
  #   peer.close
  # end
  # server.close
  # ```
  class Socket < IO
    @provider : Provider
    @io : IO?
    # Handle of a socket that is bound, but not connected yet.
    @client : IO?
    @local_addr : ::Socket::IPAddress?
    @remote_addr : ::Socket::IPAddress?
    @closed = Atomic(Bool).new(false)
    @read_timeout : Time::Span? = nil
    @write_timeout : Time::Span? = nil

    # :nodoc:
    protected def initialize(@provider : Provider, @io : IO? = nil,
                             @local_addr : ::Socket::IPAddress? = nil,
                             @remote_addr : ::Socket::IPAddress? = nil)
    end

    # Binds this socket to a local address before it is connected, to choose the
    # address and port the connection comes from. Port 0 picks a free port, which
    # `#local_address` then tells.
    #
    # Raises `NotImplementedError` if the provider cannot bind clients.
    #
    # ```
    # tcp = VSock::TCP.memory
    # server = tcp.server.new("127.0.0.1", 80)
    # socket = tcp.socket.new
    # socket.bind(Socket::IPAddress.new("127.0.0.1", 5000))
    # socket.connect(server.local_address)
    # server.accept.remote_address # => Socket::IPAddress(127.0.0.1:5000)
    # ```
    def bind(addr : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already connected") if @io
      raise ::Socket::Error.new("Already bound") if @client
      @client = @provider.bind_client(addr)
      @local_addr = addr
    end

    # Deferred connect - delegates to provider, stores returned IO
    def connect(addr : ::Socket::IPAddress, timeout : Time::Span? = nil) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already connected") if @io
      if client = @client
        io = @provider.connect_client(client, addr, timeout)
        @client = nil
      else
        io = @provider.connect(addr, timeout)
      end
      apply_timeouts(io)
      @io = io
      @remote_addr = addr
    end

    # --- IO Protocol Implementation ---

    def read(slice : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise IO::Error.new("Socket is closed")
      io.read(slice)
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise IO::Error.new("Socket is closed")
      io.write(slice)
    end

    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @io.try &.close
      @io = nil
      @client.try &.close
      @client = nil
    end

    def closed? : Bool
      @closed.get(:acquire) || (@io.try(&.closed?) || false)
    end

    def flush : Nil
      @io.try &.flush
    end

    # --- Timeouts ---

    # Returns the read timeout configured on this socket, or `nil` if none is set.
    def read_timeout : Time::Span?
      if io = @io.as?(::TCPSocket)
        io.read_timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.read_timeout
      else
        @read_timeout
      end
    end

    # Sets the read timeout for blocking read operations on this socket.
    def read_timeout=(timeout : Time::Span?) : Time::Span?
      @read_timeout = timeout
      if io = @io.as?(::TCPSocket)
        io.read_timeout = timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.read_timeout = timeout
      end
      timeout
    end

    # Returns the write timeout configured on this socket, or `nil` if none is set.
    def write_timeout : Time::Span?
      if io = @io.as?(::TCPSocket)
        io.write_timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.write_timeout
      else
        @write_timeout
      end
    end

    # Sets the write timeout for blocking write operations on this socket.
    def write_timeout=(timeout : Time::Span?) : Time::Span?
      @write_timeout = timeout
      if io = @io.as?(::TCPSocket)
        io.write_timeout = timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.write_timeout = timeout
      end
      timeout
    end

    # --- Address Methods ---

    # Returns the local `Socket::IPAddress` of this socket, raising `Socket::Error` if unavailable.
    def local_address : ::Socket::IPAddress
      io = @io || @client
      if io.is_a?(::TCPSocket)
        io.local_address
      elsif io
        if io.responds_to?(:local_addr) && (addr = io.local_addr)
          addr
        else
          @local_addr || raise ::Socket::Error.new("No local address")
        end
      else
        @local_addr || raise ::Socket::Error.new("No local address")
      end
    end

    # Returns the remote peer `Socket::IPAddress`, raising `Socket::Error` if not connected.
    def remote_address : ::Socket::IPAddress
      if io = @io.as?(::TCPSocket)
        io.remote_address
      elsif io = @io
        if io.responds_to?(:remote_addr) && (addr = io.remote_addr)
          addr
        else
          @remote_addr || raise ::Socket::Error.new("Not connected")
        end
      else
        @remote_addr || raise ::Socket::Error.new("Not connected")
      end
    end

    # --- TCP-Specific Options ---

    # Returns `true` if `TCP_NODELAY` (Nagle's algorithm disabled) is enabled on the underlying TCP socket.
    def tcp_nodelay? : Bool
      @io.as?(::TCPSocket).try(&.tcp_nodelay?) || false
    end

    # Enables or disables `TCP_NODELAY` on the underlying TCP socket (no-op for in-memory sockets).
    def tcp_nodelay=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.tcp_nodelay=(val))
      val
    end

    # Returns the `TCP_KEEPIDLE` / `TCP_KEEPALIVE` idle time in seconds (`0` for non-OS sockets).
    def tcp_keepalive_idle : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_idle) || 0
    end

    # Sets the TCP keepalive idle time in seconds on the underlying TCP socket.
    def tcp_keepalive_idle=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_idle=(val))
      val
    end

    # Returns the `TCP_KEEPINTVL` interval between keepalive probes in seconds (`0` for non-OS sockets).
    def tcp_keepalive_interval : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_interval) || 0
    end

    # Sets the interval between TCP keepalive probes in seconds on the underlying TCP socket.
    def tcp_keepalive_interval=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_interval=(val))
      val
    end

    # Returns the `TCP_KEEPCNT` maximum number of keepalive probes (`0` for non-OS sockets).
    def tcp_keepalive_count : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_count) || 0
    end

    # Sets the maximum number of TCP keepalive probes on the underlying TCP socket.
    def tcp_keepalive_count=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_count=(val))
      val
    end

    # --- Socket Options ---

    # Returns `true` if `SO_REUSEADDR` is enabled on the underlying TCP socket.
    def reuse_address? : Bool
      @io.as?(::TCPSocket).try(&.reuse_address?) || false
    end

    # Enables or disables `SO_REUSEADDR` on the underlying TCP socket.
    def reuse_address=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.reuse_address=(val))
      val
    end

    # Returns `true` if `SO_REUSEPORT` is enabled on the underlying TCP socket.
    def reuse_port? : Bool
      @io.as?(::TCPSocket).try(&.reuse_port?) || false
    end

    # Enables or disables `SO_REUSEPORT` on the underlying TCP socket.
    def reuse_port=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.reuse_port=(val))
      val
    end

    # Returns `true` if `SO_KEEPALIVE` is enabled on the underlying TCP socket.
    def keepalive? : Bool
      @io.as?(::TCPSocket).try(&.keepalive?) || false
    end

    # Enables or disables `SO_KEEPALIVE` on the underlying TCP socket.
    def keepalive=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.keepalive=(val))
      val
    end

    # Returns the `SO_LINGER` timeout in seconds, or `nil` if disabled or unsupported.
    def linger : Int32?
      @io.as?(::TCPSocket).try(&.linger)
    end

    # Sets the `SO_LINGER` timeout in seconds (or `nil` to disable) on the underlying TCP socket.
    def linger=(val : Int32?) : Int32?
      @io.as?(::TCPSocket).try(&.linger=(val))
      val
    end

    # Returns the `SO_RCVBUF` receive buffer size in bytes (`0` for non-OS sockets).
    def recv_buffer_size : Int32
      @io.as?(::TCPSocket).try(&.recv_buffer_size) || 0
    end

    # Sets the `SO_RCVBUF` receive buffer size in bytes on the underlying TCP socket.
    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.recv_buffer_size=(val))
      val
    end

    # Returns the `SO_SNDBUF` send buffer size in bytes (`0` for non-OS sockets).
    def send_buffer_size : Int32
      @io.as?(::TCPSocket).try(&.send_buffer_size) || 0
    end

    # Sets the `SO_SNDBUF` send buffer size in bytes on the underlying TCP socket.
    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Half-close ---

    # Shuts down the read half of the connection.
    def close_read : Nil
      if io = @io.as?(::TCPSocket)
        io.close_read
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.close_read
      end
    end

    # Shuts down the write half of the connection, sending EOF to the peer.
    def close_write : Nil
      if io = @io.as?(::TCPSocket)
        io.close_write
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.close_write
      end
    end

    private def apply_timeouts(io : IO) : Nil
      if rt = @read_timeout
        if tcp = io.as?(::TCPSocket)
          tcp.read_timeout = rt
        elsif linked = io.as?(VSock::Memory::LinkedSocket)
          linked.read_timeout = rt
        end
      end
      if wt = @write_timeout
        if tcp = io.as?(::TCPSocket)
          tcp.write_timeout = wt
        elsif linked = io.as?(VSock::Memory::LinkedSocket)
          linked.write_timeout = wt
        end
      end
    end
  end
end
