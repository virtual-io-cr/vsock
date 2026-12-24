module VSock::Unix
  # Virtual Unix domain server wrapper with API parity to `::UNIXServer`.
  #
  # ```
  # unix = VSock::Unix.memory
  # unix.server.open("/tmp/app.sock") do |server|
  #   client = unix.socket.new("/tmp/app.sock")
  #   server.accept do |peer|
  #     client.puts "hi"
  #     peer.gets # => "hi"
  #   end
  #   client.close
  # end
  # ```
  class Server
    @provider : Provider
    @listener : IO?
    @path : String?
    @type : ::Socket::Type
    @closed = Atomic(Bool).new(false)

    # :nodoc:
    protected def initialize(@provider : Provider, @listener : IO? = nil,
                             @path : String? = nil, @type : ::Socket::Type = ::Socket::Type::STREAM)
    end

    # Deferred bind - delegates to provider
    def bind(path : String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128) : Nil
      raise IO::Error.new("Server is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already bound") if @listener
      @listener = @provider.bind(path, type, backlog)
      @path = path
      @type = type
    end

    # Accepts the next incoming connection, blocking until one arrives, and returns a `Socket`.
    def accept : Socket
      raise IO::Error.new("Server is closed") if @closed.get(:acquire)
      listener = @listener || raise ::Socket::Error.new("Not listening")
      client_io = @provider.accept(listener)
      Socket.new(@provider, client_io, @path, @type)
    end

    # Non-blocking accept; returns the next pending `Socket`, or `nil` if none is queued or closed.
    def accept? : Socket?
      return if @closed.get(:acquire)
      listener = @listener || raise ::Socket::Error.new("Not listening")
      client_io = @provider.accept?(listener)
      return unless client_io
      Socket.new(@provider, client_io, @path, @type)
    end

    # Accepts the next incoming connection, yields it to the block, and closes it automatically.
    def accept(& : Socket ->) : Nil
      socket = accept
      begin
        yield socket
      ensure
        socket.close
      end
    end

    # Non-blocking accept that yields the connection (if available) and closes it automatically.
    def accept?(& : Socket ->) : Nil
      if socket = accept?
        begin
          yield socket
        ensure
          socket.close
        end
      end
    end

    # --- Address Methods ---

    # Returns the filesystem path this Unix server is bound to (or `""` if unbound).
    def path : String
      if listener = @listener.as?(::UNIXServer)
        listener.path || ""
      else
        @path || ""
      end
    end

    # Returns the local `Socket::UNIXAddress` this server is bound to.
    def local_address : ::Socket::UNIXAddress
      if listener = @listener.as?(::UNIXServer)
        listener.local_address
      else
        ::Socket::UNIXAddress.new(@path || "")
      end
    end

    # --- Socket Type ---

    # Returns the `Socket::Type` (`STREAM`, `DGRAM`, etc.) of this server.
    def type : ::Socket::Type
      @type
    end

    # --- Lifecycle ---

    # Closes the underlying Unix domain listener.
    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @listener.try &.close
      @listener = nil
    end

    # Returns `true` if this server or its underlying listener has been closed.
    def closed? : Bool
      @closed.get(:acquire) || (@listener.try(&.closed?) || false)
    end
  end
end
