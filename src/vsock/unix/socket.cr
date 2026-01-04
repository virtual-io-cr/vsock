module VSock::Unix
  # Virtual Unix socket wrapper implementing IO protocol.
  # Wraps a raw IO handle from the provider and delegates operations to it.
  class Socket < IO
    @provider : Provider
    @io : IO?
    @path : String?
    @type : ::Socket::Type

    # Internal constructor - used by SocketProxy
    protected def initialize(@provider : Provider, @io : IO? = nil,
                             @path : String? = nil, @type : ::Socket::Type = ::Socket::Type::STREAM)
    end

    # Deferred connect - delegates to provider, stores returned IO
    def connect(path : String, type : ::Socket::Type = ::Socket::Type::STREAM) : Nil
      raise ::Socket::Error.new("Already connected") if @io
      @io = @provider.connect(path, type)
      @path = path
      @type = type
    end

    # --- IO Protocol Implementation ---

    def read(slice : Bytes) : Int32
      io = @io || raise ::Socket::Error.new("Not connected")
      io.read(slice)
    end

    def write(slice : Bytes) : Nil
      io = @io || raise ::Socket::Error.new("Not connected")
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

    def path : String
      if io = @io.as?(::UNIXSocket)
        io.path || ""
      else
        @path || ""
      end
    end

    def local_address : ::Socket::UNIXAddress
      if io = @io.as?(::UNIXSocket)
        io.local_address
      else
        ::Socket::UNIXAddress.new(@path || "")
      end
    end

    def remote_address : ::Socket::UNIXAddress
      if io = @io.as?(::UNIXSocket)
        io.remote_address
      else
        ::Socket::UNIXAddress.new(@path || "")
      end
    end

    # --- Socket Type ---

    def type : ::Socket::Type
      @type
    end

    # --- Socket Options ---

    def recv_buffer_size : Int32
      @io.as?(::UNIXSocket).try(&.recv_buffer_size) || 0
    end

    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::UNIXSocket).try(&.recv_buffer_size=(val))
      val
    end

    def send_buffer_size : Int32
      @io.as?(::UNIXSocket).try(&.send_buffer_size) || 0
    end

    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::UNIXSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Half-close ---

    def close_read : Nil
      @io.as?(::UNIXSocket).try(&.close_read)
    end

    def close_write : Nil
      @io.as?(::UNIXSocket).try(&.close_write)
    end

    # --- DGRAM operations (for type: DGRAM sockets) ---

    def send(message : String, to addr : ::Socket::UNIXAddress) : Int32
      send(message.to_slice, to: addr)
    end

    def send(message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      io = @io || raise ::Socket::Error.new("Not connected")
      if unix = io.as?(::UNIXSocket)
        unix.send(message, to: addr)
      else
        raise ::Socket::Error.new("DGRAM send not supported on virtual socket")
      end
    end

    def receive(message : Bytes) : {Int32, ::Socket::UNIXAddress}
      io = @io || raise ::Socket::Error.new("Not connected")
      if unix = io.as?(::UNIXSocket)
        unix.receive(message)
      else
        bytes = io.read(message)
        {bytes, ::Socket::UNIXAddress.new(@path || "")}
      end
    end
  end
end
