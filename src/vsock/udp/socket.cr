module VSock::UDP
  # Virtual UDP socket wrapper implementing `IO` with API parity to `::UDPSocket`.
  #
  # Supports `#bind`, `#connect`, `#send`, `#receive`, timeouts, broadcast, and
  # multicast options through a `VSock::UDP::Provider`.
  #
  # ```
  # udp = VSock::UDP.memory
  # s1 = udp.socket.new
  # s1.bind("127.0.0.1", 0)
  # s2 = udp.socket.new
  # s2.send("hello", to: s1.local_address)
  # payload, _sender = s1.receive
  # payload # => "hello"
  # s1.close
  # s2.close
  # ```
  class Socket < IO
    # Maximum IPv4 UDP datagram payload size in bytes.
    MAX_DATAGRAM_SIZE = 65_507

    @provider : Provider
    @io : IO?
    @family : ::Socket::Family
    @local_addr : ::Socket::IPAddress?
    @connected_addr : ::Socket::IPAddress?
    @closed = Atomic(Bool).new(false)
    @read_timeout : Time::Span? = nil
    @write_timeout : Time::Span? = nil
    @multicast_interface : UInt32 = 0_u32

    # :nodoc:
    protected def initialize(@provider : Provider, @family : ::Socket::Family = ::Socket::Family::INET,
                             @io : IO? = nil, @local_addr : ::Socket::IPAddress? = nil)
    end

    # Bind the socket to a local address
    def bind(host : String, port : Int32) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      bind(::Socket::IPAddress.new(addresses.first.address, port))
    end

    def bind(addr : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already bound") if @io
      io = @provider.create(@family, addr)
      apply_timeouts(io)
      @io = io
      @local_addr = extract_local_addr(io, addr)
    end

    # Connect to a remote address (enables send without specifying destination)
    def connect(host : String, port : Int32) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      connect(::Socket::IPAddress.new(addresses.first.address, port))
    end

    def connect(addr : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @connected_addr = addr
      # Ensure we have a socket (auto-bind to ephemeral port if needed)
      if @io.nil?
        io = @provider.create(@family, nil)
        apply_timeouts(io)
        @io = io
        @local_addr = extract_local_addr(io, nil)
      end
    end

    # Send datagram to specific destination
    def send(data : String, to addr : ::Socket::IPAddress) : Int32
      send(data.to_slice, to: addr)
    end

    def send(data : Bytes, to addr : ::Socket::IPAddress) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io
      if io.nil?
        io = @provider.create(@family, nil)
        apply_timeouts(io)
        @io = io
        @local_addr = extract_local_addr(io, nil)
      end
      @provider.send(io, data, addr)
    end

    # Send datagram to connected address
    def send(data : String) : Int32
      send(data.to_slice)
    end

    def send(data : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addr = @connected_addr || raise ::Socket::Error.new("Not connected")
      send(data, to: addr)
    end

    # Receive datagram with sender address
    def receive(buffer : Bytes) : {Int32, ::Socket::IPAddress}
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Socket not bound")
      @provider.receive(io, buffer)
    end

    def receive(max_message_size : Int32 = 512) : {String, ::Socket::IPAddress}
      raise ArgumentError.new("max_message_size must be positive") if max_message_size <= 0
      if max_message_size > MAX_DATAGRAM_SIZE
        raise ArgumentError.new("max_message_size exceeds maximum UDP datagram size (#{MAX_DATAGRAM_SIZE})")
      end
      buffer = Bytes.new(max_message_size)
      bytes_read, addr = receive(buffer)
      {String.new(buffer[0, bytes_read]), addr}
    end

    # --- IO Protocol Implementation ---

    def read(slice : Bytes) : Int32
      bytes, _ = receive(slice)
      bytes
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      if addr = @connected_addr
        send(slice, to: addr)
      else
        raise ::Socket::Error.new("Not connected - use send(data, to:) instead")
      end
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

    def read_timeout : Time::Span?
      if io = @io.as?(::UDPSocket)
        io.read_timeout
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.read_timeout
      else
        @read_timeout
      end
    end

    def read_timeout=(timeout : Time::Span?) : Time::Span?
      @read_timeout = timeout
      if io = @io.as?(::UDPSocket)
        io.read_timeout = timeout
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.read_timeout = timeout
      end
      timeout
    end

    def write_timeout : Time::Span?
      if io = @io.as?(::UDPSocket)
        io.write_timeout
      else
        @write_timeout
      end
    end

    def write_timeout=(timeout : Time::Span?) : Time::Span?
      @write_timeout = timeout
      if io = @io.as?(::UDPSocket)
        io.write_timeout = timeout
      end
      timeout
    end

    # --- Address Methods ---

    def local_address : ::Socket::IPAddress
      if io = @io.as?(::UDPSocket)
        io.local_address
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.local_addr
      else
        @local_addr || raise ::Socket::Error.new("Not bound")
      end
    end

    def remote_address : ::Socket::IPAddress
      @connected_addr || raise ::Socket::Error.new("Not connected")
    end

    # --- Socket Options ---

    def broadcast? : Bool
      @io.as?(::UDPSocket).try(&.broadcast?) || false
    end

    def broadcast=(val : Bool) : Bool
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @provider.set_broadcast(@io, val)
    end

    def reuse_address? : Bool
      @io.as?(::UDPSocket).try(&.reuse_address?) || false
    end

    def reuse_address=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.reuse_address=(val))
      val
    end

    def reuse_port? : Bool
      @io.as?(::UDPSocket).try(&.reuse_port?) || false
    end

    def reuse_port=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.reuse_port=(val))
      val
    end

    def recv_buffer_size : Int32
      @io.as?(::UDPSocket).try(&.recv_buffer_size) || 0
    end

    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.recv_buffer_size=(val))
      val
    end

    def send_buffer_size : Int32
      @io.as?(::UDPSocket).try(&.send_buffer_size) || 0
    end

    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Multicast ---

    def multicast_loopback? : Bool
      @io.as?(::UDPSocket).try(&.multicast_loopback?) || false
    end

    def multicast_loopback=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.multicast_loopback=(val))
      val
    end

    def multicast_hops : Int32
      @io.as?(::UDPSocket).try(&.multicast_hops) || 1
    end

    def multicast_hops=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.multicast_hops=(val))
      val
    end

    def multicast_interface : UInt32
      @multicast_interface
    end

    def multicast_interface=(val : UInt32) : UInt32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @multicast_interface = val
      if io = @io.as?(::UDPSocket)
        io.multicast_interface(val) if @family == ::Socket::Family::INET6
      end
      val
    end

    def multicast_interface(index : UInt32) : Nil
      self.multicast_interface = index
    end

    def multicast_interface(address : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @io.as?(::UDPSocket).try(&.multicast_interface(address))
    end

    def join_group(address : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @provider.join_group(@io, address)
    end

    def leave_group(address : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @io.as?(::UDPSocket).try(&.leave_group(address))
    end

    private def extract_local_addr(io : IO, fallback : ::Socket::IPAddress?) : ::Socket::IPAddress?
      if udp = io.as?(::UDPSocket)
        udp.local_address
      elsif virt = io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        virt.local_addr
      elsif io.responds_to?(:local_addr)
        io.local_addr
      else
        fallback
      end
    end

    private def apply_timeouts(io : IO) : Nil
      if rt = @read_timeout
        if udp = io.as?(::UDPSocket)
          udp.read_timeout = rt
        elsif virt = io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
          virt.read_timeout = rt
        end
      end
      if wt = @write_timeout
        if udp = io.as?(::UDPSocket)
          udp.write_timeout = wt
        end
      end
    end
  end
end
