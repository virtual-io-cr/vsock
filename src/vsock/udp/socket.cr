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

    # Binds the socket to the local `host` and `port` (resolving `host` via the provider).
    def bind(host : String, port : Int32) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      bind(::Socket::IPAddress.new(addresses.first.address, port))
    end

    # Binds the socket directly to the given local `Socket::IPAddress`.
    def bind(addr : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      raise ::Socket::Error.new("Already bound") if @io
      io = @provider.create(@family, addr)
      apply_timeouts(io)
      @io = io
      @local_addr = extract_local_addr(io, addr)
    end

    # Sets the default remote peer by resolving `host` and `port`, allowing
    # `#send(data)` and `#write` without specifying a destination address.
    def connect(host : String, port : Int32) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      connect(::Socket::IPAddress.new(addresses.first.address, port))
    end

    # Sets the default remote peer to `addr`, auto-binding an ephemeral local
    # address if the socket is not yet bound.
    def connect(addr : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @provider.connect(addr)
      @connected_addr = addr
      # Ensure we have a socket (auto-bind to ephemeral port if needed)
      if @io.nil?
        io = @provider.create(@family, nil)
        apply_timeouts(io)
        @io = io
        @local_addr = extract_local_addr(io, nil)
      end
    end

    # Sends a UTF-8 string datagram to `addr` and returns the number of bytes sent.
    def send(data : String, to addr : ::Socket::IPAddress) : Int32
      send(data.to_slice, to: addr)
    end

    # Sends a raw byte datagram to `addr`, auto-binding if needed, and returns bytes sent.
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

    # Sends a string datagram to the `#connect`ed remote address.
    def send(data : String) : Int32
      send(data.to_slice)
    end

    # Sends a raw byte datagram to the `#connect`ed remote address.
    def send(data : Bytes) : Int32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      addr = @connected_addr || raise ::Socket::Error.new("Not connected")
      send(data, to: addr)
    end

    # Receives a datagram into `buffer` and returns `{bytes_read, sender_address}`.
    def receive(buffer : Bytes) : {Int32, ::Socket::IPAddress}
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      io = @io || raise ::Socket::Error.new("Socket not bound")
      @provider.receive(io, buffer)
    end

    # Receives up to `max_message_size` bytes as a `String` and returns `{payload, sender_address}`.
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

    # Returns the read timeout configured on this UDP socket, or `nil` if none is set.
    def read_timeout : Time::Span?
      if io = @io.as?(::UDPSocket)
        io.read_timeout
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.read_timeout
      else
        @read_timeout
      end
    end

    # Sets the read timeout for blocking `#receive` / `#read` calls.
    def read_timeout=(timeout : Time::Span?) : Time::Span?
      @read_timeout = timeout
      if io = @io.as?(::UDPSocket)
        io.read_timeout = timeout
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.read_timeout = timeout
      end
      timeout
    end

    # Returns the write timeout configured on this UDP socket, or `nil` if none is set.
    def write_timeout : Time::Span?
      if io = @io.as?(::UDPSocket)
        io.write_timeout
      else
        @write_timeout
      end
    end

    # Sets the write timeout on the underlying UDP socket.
    def write_timeout=(timeout : Time::Span?) : Time::Span?
      @write_timeout = timeout
      if io = @io.as?(::UDPSocket)
        io.write_timeout = timeout
      end
      timeout
    end

    # --- Address Methods ---

    # Returns the local `Socket::IPAddress` this socket is bound to, raising `Socket::Error` if unbound.
    def local_address : ::Socket::IPAddress
      if io = @io.as?(::UDPSocket)
        io.local_address
      elsif io = @io.as?(VSock::Memory::Gateway::VirtualUDPSocket)
        io.local_addr
      else
        @local_addr || raise ::Socket::Error.new("Not bound")
      end
    end

    # Returns the `#connect`ed remote `Socket::IPAddress`, raising `Socket::Error` if not connected.
    def remote_address : ::Socket::IPAddress
      @connected_addr || raise ::Socket::Error.new("Not connected")
    end

    # --- Socket Options ---

    # Returns `true` if `SO_BROADCAST` is enabled on the underlying UDP socket.
    def broadcast? : Bool
      @io.as?(::UDPSocket).try(&.broadcast?) || false
    end

    # Enables or disables `SO_BROADCAST` through the provider (subject to filtering middleware).
    def broadcast=(val : Bool) : Bool
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @provider.set_broadcast(@io, val)
    end

    # Returns `true` if `SO_REUSEADDR` is enabled on the underlying UDP socket.
    def reuse_address? : Bool
      @io.as?(::UDPSocket).try(&.reuse_address?) || false
    end

    # Enables or disables `SO_REUSEADDR` on the underlying UDP socket.
    def reuse_address=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.reuse_address=(val))
      val
    end

    # Returns `true` if `SO_REUSEPORT` is enabled on the underlying UDP socket.
    def reuse_port? : Bool
      @io.as?(::UDPSocket).try(&.reuse_port?) || false
    end

    # Enables or disables `SO_REUSEPORT` on the underlying UDP socket.
    def reuse_port=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.reuse_port=(val))
      val
    end

    # Returns the `SO_RCVBUF` receive buffer size in bytes (`0` for non-OS sockets).
    def recv_buffer_size : Int32
      @io.as?(::UDPSocket).try(&.recv_buffer_size) || 0
    end

    # Sets the `SO_RCVBUF` receive buffer size in bytes on the underlying UDP socket.
    def recv_buffer_size=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.recv_buffer_size=(val))
      val
    end

    # Returns the `SO_SNDBUF` send buffer size in bytes (`0` for non-OS sockets).
    def send_buffer_size : Int32
      @io.as?(::UDPSocket).try(&.send_buffer_size) || 0
    end

    # Sets the `SO_SNDBUF` send buffer size in bytes on the underlying UDP socket.
    def send_buffer_size=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.send_buffer_size=(val))
      val
    end

    # --- Multicast ---

    # Returns `true` if multicast loopback is enabled on the underlying UDP socket.
    def multicast_loopback? : Bool
      @io.as?(::UDPSocket).try(&.multicast_loopback?) || false
    end

    # Enables or disables multicast loopback on the underlying UDP socket.
    def multicast_loopback=(val : Bool) : Bool
      @io.as?(::UDPSocket).try(&.multicast_loopback=(val))
      val
    end

    # Returns the multicast TTL / hop limit (`1` by default for non-OS sockets).
    def multicast_hops : Int32
      @io.as?(::UDPSocket).try(&.multicast_hops) || 1
    end

    # Sets the multicast TTL / hop limit on the underlying UDP socket.
    def multicast_hops=(val : Int32) : Int32
      @io.as?(::UDPSocket).try(&.multicast_hops=(val))
      val
    end

    # Returns the configured outgoing multicast network interface index.
    def multicast_interface : UInt32
      @multicast_interface
    end

    # Sets the outgoing multicast network interface index (applied on IPv6 OS sockets).
    def multicast_interface=(val : UInt32) : UInt32
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @multicast_interface = val
      if io = @io.as?(::UDPSocket)
        io.multicast_interface(val) if @family == ::Socket::Family::INET6
      end
      val
    end

    # Sets the outgoing multicast interface by interface `index`.
    def multicast_interface(index : UInt32) : Nil
      self.multicast_interface = index
    end

    # Sets the outgoing multicast interface by IP `address`.
    def multicast_interface(address : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @io.as?(::UDPSocket).try(&.multicast_interface(address))
    end

    # Joins the multicast group at `address` via the provider (subject to filtering middleware).
    def join_group(address : ::Socket::IPAddress) : Nil
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      @provider.join_group(@io, address)
    end

    # Leaves the multicast group at `address` on the underlying UDP socket.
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
