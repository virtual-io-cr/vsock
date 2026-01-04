module VSock::Memory
  # Cross-socket buffer with separate read/write positions.
  # Used for bidirectional communication between linked sockets.
  class SharedBuffer
    @bytes = IO::Memory.new
    @read_pos = 0_i64
    @mutex = Mutex.new
    @closed = false
    @data_available = Channel(Nil).new # Unbuffered channel for condition variable semantics

    def write(data : Bytes) : Nil
      @mutex.synchronize do
        raise IO::Error.new("Buffer is closed") if @closed
        @bytes.write(data)
      end
      # Signal data availability (non-blocking)
      select
      when @data_available.send(nil)
        # Signal sent
      else
        # No one waiting
      end
    end

    def read(dest : Bytes) : Int32
      loop do
        @mutex.synchronize do
          # Try to read available data
          available = @bytes.size - @read_pos
          if available > 0
            bytes_to_read = Math.min(dest.size.to_i64, available).to_i32
            @bytes.to_slice[@read_pos, bytes_to_read].copy_to(dest)
            @read_pos += bytes_to_read
            return bytes_to_read
          end

          # No data available and buffer closed = EOF
          return 0 if @closed
        end

        # Wait for data or close
        @data_available.receive
      end
    end

    def close : Nil
      @mutex.synchronize do
        @closed = true
      end
      # Signal data availability to unblock readers
      select
      when @data_available.send(nil)
        # Signal sent
      else
        # Channel full, signal already pending
      end
    end

    def closed? : Bool
      @mutex.synchronize { @closed }
    end
  end
end
