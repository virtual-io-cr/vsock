require "./shared_buffer"

module VSock::Memory
  # Bidirectional mock socket using cross-connected SharedBuffers.
  # Data written to one socket is read from the paired socket.
  class LinkedSocket < IO
    @write_buffer : SharedBuffer
    @read_buffer : SharedBuffer
    @closed = false
    property local_addr : ::Socket::IPAddress?
    property remote_addr : ::Socket::IPAddress?

    def initialize(@write_buffer : SharedBuffer, @read_buffer : SharedBuffer)
    end

    def read(slice : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed
      @read_buffer.read(slice)
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is closed") if @closed
      @write_buffer.write(slice)
    end

    def close : Nil
      return if @closed
      @closed = true
      @write_buffer.close
    end

    def closed? : Bool
      @closed
    end

    def flush : Nil
      # No-op for memory buffer
    end

    # Create a pair of cross-connected sockets.
    # Data written to socket_a is read from socket_b and vice versa.
    def self.create_pair : {LinkedSocket, LinkedSocket}
      a_to_b = SharedBuffer.new
      b_to_a = SharedBuffer.new
      socket_a = LinkedSocket.new(write_buffer: a_to_b, read_buffer: b_to_a)
      socket_b = LinkedSocket.new(write_buffer: b_to_a, read_buffer: a_to_b)
      {socket_a, socket_b}
    end
  end
end
