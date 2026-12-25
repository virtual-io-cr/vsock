require "./shared_buffer"

module VSock::Memory
  # Bidirectional in-memory socket backed by a pair of cross-connected
  # `SharedBuffer` ring buffers, with half-close and read/write timeout support.
  #
  # ```
  # a, b = VSock::Memory::LinkedSocket.create_pair
  # a.puts "ping"
  # b.gets # => "ping"
  # a.close
  # b.close
  # ```
  class LinkedSocket < IO
    @write_buffer : SharedBuffer
    @read_buffer : SharedBuffer
    @closed = Atomic(Bool).new(false)
    @read_closed = Atomic(Bool).new(false)
    @write_closed = Atomic(Bool).new(false)
    # Virtual local IP address associated with this socket endpoint, if any.
    property local_addr : ::Socket::IPAddress?

    # Virtual remote peer IP address associated with this socket endpoint, if any.
    property remote_addr : ::Socket::IPAddress?

    # :nodoc:
    # Called once, when this endpoint is closed.
    property on_close : Proc(Nil)?

    # Creates a `LinkedSocket` backed by separate `write_buffer` and `read_buffer` rings.
    def initialize(@write_buffer : SharedBuffer, @read_buffer : SharedBuffer)
    end

    def read(slice : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      return 0 if @read_closed.get(:acquire)
      @read_buffer.read(slice)
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire) || @write_closed.get(:acquire)
      @write_buffer.write(slice)
    end

    # Closes the read half of the socket so subsequent reads return EOF (`0`).
    def close_read : Nil
      return if @read_closed.swap(true, :acquire_release)
      @read_buffer.close
    end

    # Closes the write half of the socket, signaling EOF to the peer's read end.
    def close_write : Nil
      return if @write_closed.swap(true, :acquire_release)
      @write_buffer.close
    end

    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @read_closed.set(true, :release)
      @write_closed.set(true, :release)
      @write_buffer.close
      @read_buffer.close
      @on_close.try &.call
    end

    def closed? : Bool
      @closed.get(:acquire)
    end

    # Returns the read timeout configured on the underlying read buffer, if any.
    def read_timeout : Time::Span?
      @read_buffer.read_timeout
    end

    # Sets the read timeout on the underlying read buffer.
    def read_timeout=(timeout : Time::Span?) : Time::Span?
      @read_buffer.read_timeout = timeout
    end

    # Returns the write timeout configured on the underlying write buffer, if any.
    def write_timeout : Time::Span?
      @write_buffer.write_timeout
    end

    # Sets the write timeout on the underlying write buffer.
    def write_timeout=(timeout : Time::Span?) : Time::Span?
      @write_buffer.write_timeout = timeout
    end

    def flush : Nil
      # No-op for memory buffer
    end

    # Create a pair of cross-connected sockets.
    # Data written to socket_a is read from socket_b and vice versa.
    def self.create_pair(buffer_capacity : Int32 = SharedBuffer::DEFAULT_CAPACITY) : {LinkedSocket, LinkedSocket}
      a_to_b = SharedBuffer.new(buffer_capacity)
      b_to_a = SharedBuffer.new(buffer_capacity)
      socket_a = LinkedSocket.new(write_buffer: a_to_b, read_buffer: b_to_a)
      socket_b = LinkedSocket.new(write_buffer: b_to_a, read_buffer: a_to_b)
      {socket_a, socket_b}
    end
  end
end
