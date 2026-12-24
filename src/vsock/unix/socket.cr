module VSock::Unix
  # Virtual Unix domain socket wrapper implementing `IO` with API parity to `::UNIXSocket`.
  #
  # ```
  # unix = VSock::Unix.memory
  # left, right = unix.socket.pair
  # left.puts "hello"
  # right.gets # => "hello"
  # left.close
  # right.close
  # ```
  class Socket < IO
    @provider : Provider
    @io : IO?
    @path : String?
    @type : ::Socket::Type
    @closed = Atomic(Bool).new(false)
    @read_timeout : Time::Span? = nil
    @write_timeout : Time::Span? = nil

    # :nodoc:
    protected def initialize(@provider : Provider, @io : IO? = nil,
                             @path : String? = nil, @type : ::Socket::Type = ::Socket::Type::STREAM)
    end

    # Deferred connect - delegates to provider, stores returned IO
    def connect(path : String, type : ::Socket::Type = ::Socket::Type::STREAM) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already connected") if @io
      io = @provider.connect(path, type)
      apply_timeouts(io)
      @io = io
      @path = path
      @type = type
    end

    # --- IO Protocol Implementation ---

    def read(slice : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Not connected")
      io.read(slice)
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Not connected")
      io.write(slice)
    end

    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @io.try &.close
      @io = nil
    end

    def closed? : Bool
      @closed.get(:acquire) || (@io.try(&.closed?) || false)
    end

    def flush : Nil
      @io.try &.flush
    end

    # --- Timeouts ---

    # Returns the read timeout configured on this Unix socket, or `nil` if none is set.
    def read_timeout : Time::Span?
      if io = @io.as?(::UNIXSocket)
        io.read_timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.read_timeout
      else
        @read_timeout
      end
    end

    # Sets the read timeout for blocking read operations on this Unix socket.
    def read_timeout=(timeout : Time::Span?) : Time::Span?
      @read_timeout = timeout
      if io = @io.as?(::UNIXSocket)
        io.read_timeout = timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.read_timeout = timeout
      end
      timeout
    end

    # Returns the write timeout configured on this Unix socket, or `nil` if none is set.
    def write_timeout : Time::Span?
      if io = @io.as?(::UNIXSocket)
        io.write_timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.write_timeout
      else
        @write_timeout
      end
    end

    # Sets the write timeout for blocking write operations on this Unix socket.
    def write_timeout=(timeout : Time::Span?) : Time::Span?
      @write_timeout = timeout
      if io = @io.as?(::UNIXSocket)
        io.write_timeout = timeout
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.write_timeout = timeout
      end
      timeout
    end

    # --- Address Methods ---

    # Returns the filesystem path associated with this Unix socket (or `""` for unnamed pairs).
    def path : String
      if io = @io.as?(::UNIXSocket)
        io.path || ""
      else
        @path || ""
      end
    end

    # Returns the local `Socket::UNIXAddress` of this socket.
    def local_address : ::Socket::UNIXAddress
      if io = @io.as?(::UNIXSocket)
        io.local_address
      else
        ::Socket::UNIXAddress.new(@path || "")
      end
    end

    # Returns the remote peer `Socket::UNIXAddress` of this socket.
    def remote_address : ::Socket::UNIXAddress
      if io = @io.as?(::UNIXSocket)
        io.remote_address
      else
        ::Socket::UNIXAddress.new(@path || "")
      end
    end

    # --- Socket Type ---

    # Returns the `Socket::Type` (`STREAM`, `DGRAM`, etc.) of this socket.
    def type : ::Socket::Type
      @type
    end

    # --- Socket Options ---

    # Returns the `SO_RCVBUF` receive buffer size in bytes (`0` for non-OS sockets).
    def recv_buffer_size : Int32
      @io.as?(::UNIXSocket).try(&.recv_buffer_size) || 0
    end

    # Sets the `SO_RCVBUF` receive buffer size in bytes on the underlying Unix socket.
    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::UNIXSocket).try(&.recv_buffer_size=(val))
      val
    end

    # Returns the `SO_SNDBUF` send buffer size in bytes (`0` for non-OS sockets).
    def send_buffer_size : Int32
      @io.as?(::UNIXSocket).try(&.send_buffer_size) || 0
    end

    # Sets the `SO_SNDBUF` send buffer size in bytes on the underlying Unix socket.
    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::UNIXSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Half-close ---

    # Shuts down the read half of the Unix socket connection.
    def close_read : Nil
      if io = @io.as?(::UNIXSocket)
        io.close_read
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.close_read
      end
    end

    # Shuts down the write half of the Unix socket connection, sending EOF to the peer.
    def close_write : Nil
      if io = @io.as?(::UNIXSocket)
        io.close_write
      elsif io = @io.as?(VSock::Memory::LinkedSocket)
        io.close_write
      end
    end

    # --- DGRAM operations (for type: DGRAM sockets) ---

    # Sends a UTF-8 string datagram to `addr` and returns the number of bytes sent.
    def send(message : String, to addr : ::Socket::UNIXAddress) : Int32
      send(message.to_slice, to: addr)
    end

    # Sends a raw byte datagram to `addr` via the provider and returns the number of bytes sent.
    def send(message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Not connected")
      @provider.send(io, message, to: addr)
    end

    # Receives a datagram into `message` and returns `{bytes_read, sender_address}`.
    def receive(message : Bytes) : {Int32, ::Socket::UNIXAddress}
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Not connected")
      if unix = io.as?(::UNIXSocket)
        unix.receive(message)
      else
        bytes = io.read(message)
        {bytes, ::Socket::UNIXAddress.new(@path || "")}
      end
    end

    private def apply_timeouts(io : IO) : Nil
      if rt = @read_timeout
        if unix = io.as?(::UNIXSocket)
          unix.read_timeout = rt
        elsif linked = io.as?(VSock::Memory::LinkedSocket)
          linked.read_timeout = rt
        end
      end
      if wt = @write_timeout
        if unix = io.as?(::UNIXSocket)
          unix.write_timeout = wt
        elsif linked = io.as?(VSock::Memory::LinkedSocket)
          linked.write_timeout = wt
        end
      end
    end
  end
end
