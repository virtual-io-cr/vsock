module VSock::Memory
  # Bounded cross-socket ring buffer with atomic head/tail pointers and
  # buffered/closable wake channels for backpressure and zero lost wakeups.
  #
  # SPSC fast path is completely lock-free (single atomic CAS + memory copy).
  # Concurrent multi-producer or multi-consumer calls serialize cleanly via
  # per-direction atomic flags without ever blocking readers against writers.
  class SharedBuffer
    # Default ring buffer capacity in bytes (256 KiB).
    DEFAULT_CAPACITY = 262_144 # 256 KiB

    # Maximum unread bytes this ring buffer can hold before writers block.
    getter capacity : Int32

    # Optional timeout applied to blocking `#read` calls.
    property read_timeout : Time::Span? = nil

    # Optional timeout applied to blocking `#write` calls.
    property write_timeout : Time::Span? = nil

    @buffer : Bytes
    @head = Atomic(Int64).new(0_i64)
    @tail = Atomic(Int64).new(0_i64)
    @closed = Atomic(Bool).new(false)
    @read_busy = Atomic(Bool).new(false)
    @write_busy = Atomic(Bool).new(false)
    @read_ready = Channel(Nil).new(1)
    @write_ready = Channel(Nil).new(1)

    # Creates a new ring buffer with the given `max_capacity` in bytes.
    # Raises `ArgumentError` if `max_capacity <= 0`.
    def initialize(max_capacity : Int32 = DEFAULT_CAPACITY)
      raise ArgumentError.new("max_capacity must be positive") if max_capacity <= 0
      @capacity = max_capacity
      @buffer = Bytes.new(max_capacity)
    end

    # Returns the number of unread bytes currently buffered.
    def available : Int64
      @tail.get(:acquire) - @head.get(:acquire)
    end

    # Returns `true` if this buffer has been closed.
    def closed? : Bool
      @closed.get(:acquire)
    end

    # Writes all bytes in `data` to the ring buffer, blocking when full until
    # space becomes available, `#write_timeout` expires, or the buffer closes.
    def write(data : Bytes) : Nil
      raise IO::Error.new("Buffer is closed") if @closed.get(:acquire)
      return if data.empty?

      wt = @write_timeout
      deadline = wt ? Time.instant + wt : nil
      offset = 0

      while offset < data.size
        raise IO::Error.new("Buffer is closed") if @closed.get(:acquire)

        written = try_write(data[offset..])
        if written > 0
          offset += written
          signal_read_ready
          next
        end

        # Buffer is full; wait for reader to drain or buffer to close
        raise IO::Error.new("Buffer is closed") if @closed.get(:acquire)
        wait_channel(@write_ready, deadline, "Write timed out")
      end
    end

    # Reads up to `dest.size` bytes from the ring buffer, blocking when empty
    # until data arrives, `#read_timeout` expires, or the buffer closes (returning `0`).
    def read(dest : Bytes) : Int32
      return 0 if dest.empty?

      rt = @read_timeout
      deadline = rt ? Time.instant + rt : nil

      loop do
        n = try_read(dest)
        if n > 0
          signal_write_ready
          return n
        end

        # Re-check closed after confirming buffer is empty (drains unread data before EOF)
        return 0 if @closed.get(:acquire)

        wait_channel(@read_ready, deadline, "Read timed out")
      end
    end

    # Closes the buffer and wakes any blocked readers or writers.
    # Unread bytes remain readable until drained.
    def close : Nil
      return if @closed.swap(true, :acquire_release)
      @read_ready.close
      @write_ready.close
    end

    private def try_write(chunk : Bytes) : Int32
      acquire_write_slot
      begin
        raise IO::Error.new("Buffer is closed") if @closed.get(:acquire)

        tail = @tail.get(:relaxed)
        head = @head.get(:acquire)
        used = tail - head
        free = @capacity.to_i64 - used
        return 0 if free <= 0

        to_write = Math.min(chunk.size.to_i64, free).to_i32
        pos = (tail % @capacity).to_i32
        first_part = Math.min(to_write, @capacity - pos)

        chunk[0, first_part].copy_to(@buffer[pos, first_part])
        if to_write > first_part
          second_part = to_write - first_part
          chunk[first_part, second_part].copy_to(@buffer[0, second_part])
        end

        @tail.set(tail + to_write, :release)
        to_write
      ensure
        @write_busy.set(false, :release)
      end
    end

    private def try_read(dest : Bytes) : Int32
      acquire_read_slot
      begin
        head = @head.get(:relaxed)
        tail = @tail.get(:acquire)
        avail = tail - head
        return 0 if avail <= 0

        to_read = Math.min(dest.size.to_i64, avail).to_i32
        pos = (head % @capacity).to_i32
        first_part = Math.min(to_read, @capacity - pos)

        @buffer[pos, first_part].copy_to(dest[0, first_part])
        if to_read > first_part
          second_part = to_read - first_part
          @buffer[0, second_part].copy_to(dest[first_part, second_part])
        end

        @head.set(head + to_read, :release)
        to_read
      ensure
        @read_busy.set(false, :release)
      end
    end

    private def acquire_write_slot : Nil
      until @write_busy.compare_and_set(false, true)[1]
        Fiber.yield
      end
    end

    private def acquire_read_slot : Nil
      until @read_busy.compare_and_set(false, true)[1]
        Fiber.yield
      end
    end

    private def signal_read_ready : Nil
      select
      when @read_ready.send(nil)
      else
      end
    rescue Channel::ClosedError
    end

    private def signal_write_ready : Nil
      select
      when @write_ready.send(nil)
      else
      end
    rescue Channel::ClosedError
    end

    private def wait_channel(ch : Channel(Nil), deadline : Time::Instant?, timeout_message : String) : Nil
      if deadline
        remaining = deadline - Time.instant
        raise IO::TimeoutError.new(timeout_message) if remaining <= Time::Span.zero

        select
        when ch.receive?
        when timeout(remaining)
          raise IO::TimeoutError.new(timeout_message)
        end
      else
        ch.receive?
      end
    end
  end
end
