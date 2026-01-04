module VSock::TCP
  # Virtual TCP socket wrapper implementing IO protocol.
  # Wraps a raw IO handle from the provider and delegates operations to it.
  class Socket < IO
    @provider : Provider
    @io : IO?
    @local_addr : ::Socket::IPAddress?
    @remote_addr : ::Socket::IPAddress?

    # Internal constructor - used by SocketProxy
    protected def initialize(@provider : Provider, @io : IO? = nil,
                             @local_addr : ::Socket::IPAddress? = nil,
                             @remote_addr : ::Socket::IPAddress? = nil)
    end

    # Deferred connect - delegates to provider, stores returned IO
    def connect(addr : ::Socket::IPAddress, timeout : Time::Span? = nil) : Nil
      raise ::Socket::Error.new("Already connected") if @io
      @io = @provider.connect(addr, timeout)
      @remote_addr = addr
    end

    # --- IO Protocol Implementation ---

    def read(slice : Bytes) : Int32
      io = @io
      raise IO::Error.new("Socket is closed") if io.nil?
      io.read(slice)
    end

    def write(slice : Bytes) : Nil
      io = @io
      raise IO::Error.new("Socket is closed") if io.nil?
      io.write(slice)
    end

    def close : Nil
      @io.try &.close
      @io = nil
    end

    def closed? : Bool
      @io.nil? || (@io.try(&.closed?) || false)
    end

    def flush : Nil
      @io.try &.flush
    end

    # --- Address Methods ---

    def local_address : ::Socket::IPAddress
      if io = @io.as?(::TCPSocket)
        io.local_address
      elsif io = @io
        if io.responds_to?(:local_addr) && (addr = io.local_addr)
          addr
        else
          @local_addr || raise ::Socket::Error.new("No local address")
        end
      else
        @local_addr || raise ::Socket::Error.new("No local address")
      end
    end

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

    def tcp_nodelay? : Bool
      @io.as?(::TCPSocket).try(&.tcp_nodelay?) || false
    end

    def tcp_nodelay=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.tcp_nodelay=(val))
      val
    end

    def tcp_keepalive_idle : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_idle) || 0
    end

    def tcp_keepalive_idle=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_idle=(val))
      val
    end

    def tcp_keepalive_interval : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_interval) || 0
    end

    def tcp_keepalive_interval=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_interval=(val))
      val
    end

    def tcp_keepalive_count : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_count) || 0
    end

    def tcp_keepalive_count=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.tcp_keepalive_count=(val))
      val
    end

    # --- Socket Options ---

    def reuse_address? : Bool
      @io.as?(::TCPSocket).try(&.reuse_address?) || false
    end

    def reuse_address=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.reuse_address=(val))
      val
    end

    def reuse_port? : Bool
      @io.as?(::TCPSocket).try(&.reuse_port?) || false
    end

    def reuse_port=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.reuse_port=(val))
      val
    end

    def keepalive? : Bool
      @io.as?(::TCPSocket).try(&.keepalive?) || false
    end

    def keepalive=(val : Bool) : Bool
      @io.as?(::TCPSocket).try(&.keepalive=(val))
      val
    end

    def linger : Int32?
      @io.as?(::TCPSocket).try(&.linger)
    end

    def linger=(val : Int32?) : Int32?
      @io.as?(::TCPSocket).try(&.linger=(val))
      val
    end

    def recv_buffer_size : Int32
      @io.as?(::TCPSocket).try(&.recv_buffer_size) || 0
    end

    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.recv_buffer_size=(val))
      val
    end

    def send_buffer_size : Int32
      @io.as?(::TCPSocket).try(&.send_buffer_size) || 0
    end

    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::TCPSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Half-close ---

    def close_read : Nil
      @io.as?(::TCPSocket).try(&.close_read)
    end

    def close_write : Nil
      @io.as?(::TCPSocket).try(&.close_write)
    end
  end
end
