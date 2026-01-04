module VSock::UDP
  # Virtual UDP socket wrapper implementing IO protocol.
  # Wraps a raw IO handle from the provider and delegates operations to it.
  class Socket < IO
    @provider : Provider
    @io : IO?
    @family : ::Socket::Family
    @local_addr : ::Socket::IPAddress?
    @connected_addr : ::Socket::IPAddress?

    # Internal constructor - used by SocketProxy
    protected def initialize(@provider : Provider, @family : ::Socket::Family = ::Socket::Family::INET,
                             @io : IO? = nil, @local_addr : ::Socket::IPAddress? = nil)
    end

    # Bind the socket to a local address
    def bind(host : String, port : Int32) : Nil
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      bind(::Socket::IPAddress.new(addresses.first.address, port))
    end

    def bind(addr : ::Socket::IPAddress) : Nil
      raise ::Socket::Error.new("Already bound") if @io
      @io = @provider.create(@family, addr)

      if io = @io
        if io.is_a?(::UDPSocket)
          @local_addr = io.local_address.as(::Socket::IPAddress)
        elsif io.responds_to?(:local_addr)
          @local_addr = io.local_addr
        else
          @local_addr = addr
        end
      else
        @local_addr = addr
      end
    end

    # Connect to a remote address (enables send without specifying destination)
    def connect(host : String, port : Int32) : Nil
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?
      connect(::Socket::IPAddress.new(addresses.first.address, port))
    end

    def connect(addr : ::Socket::IPAddress) : Nil
      @connected_addr = addr
      # Ensure we have a socket (auto-bind to ephemeral port if needed)
      @io ||= @provider.create(@family, nil)
    end

    # Send datagram to specific destination
    def send(data : String, to addr : ::Socket::IPAddress) : Int32
      send(data.to_slice, to: addr)
    end

    def send(data : Bytes, to addr : ::Socket::IPAddress) : Int32
      io = @io
      if io.nil?
        io = @provider.create(@family, nil)
        @io = io
      end
      @provider.send(io, data, addr)
    end

    # Send datagram to connected address
    def send(data : String) : Int32
      send(data.to_slice)
    end

    def send(data : Bytes) : Int32
      addr = @connected_addr || raise ::Socket::Error.new("Not connected")
      send(data, to: addr)
    end

    # Receive datagram with sender address
    def receive(buffer : Bytes) : {Int32, ::Socket::IPAddress}
      io = @io || raise ::Socket::Error.new("Socket not bound")
      @provider.receive(io, buffer)
    end

    def receive(max_message_size : Int32 = 512) : {String, ::Socket::IPAddress}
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
      if addr = @connected_addr
        send(slice, to: addr)
      else
        raise ::Socket::Error.new("Not connected - use send(data, to:) instead")
      end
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
      if io = @io.as?(::UDPSocket)
        io.local_address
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
      @io.as?(::UDPSocket).try(&.broadcast=(val))
      val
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
      @multicast_interface ||= 0_u32
    end

    def multicast_interface=(val : UInt32) : UInt32
      @multicast_interface = val
      @io.as?(::UDPSocket).try(&.multicast_interface(val))
      val
    end

    def join_group(address : ::Socket::IPAddress) : Nil
      @io.as?(::UDPSocket).try(&.join_group(address))
    end

    def leave_group(address : ::Socket::IPAddress) : Nil
      @io.as?(::UDPSocket).try(&.leave_group(address))
    end
  end
end
