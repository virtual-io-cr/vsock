require "./linked_socket"

module VSock::Memory
  # :nodoc:
  # A TCP client bound to a local address, but not connected yet. It holds the
  # address until it is closed, or the connection made from it is.
  class VirtualTCPClient < IO
    getter local_addr : ::Socket::IPAddress

    @connected = Atomic(Bool).new(false)
    @closed = Atomic(Bool).new(false)
    @released = Atomic(Bool).new(false)

    def initialize(@local_addr : ::Socket::IPAddress, @gateway : Gateway)
    end

    def connect(target : ::Socket::IPAddress, timeout : Time::Span?) : LinkedSocket
      raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
      unless target.family == @local_addr.family
        raise IO::Error.new("Cannot connect from #{@local_addr} to #{target}: address families differ")
      end
      raise IO::Error.new("Already connected") if @connected.swap(true, :acquire_release)

      begin
        socket, _ = @gateway.connect_tcp(target, timeout: timeout, client_addr: source_address)
      rescue ex
        @connected.set(false, :release)
        release if @closed.get(:acquire)
        raise ex
      end
      socket.on_close = -> { release }
      socket
    end

    def read(slice : Bytes) : Int32
      raise IO::Error.new("Socket is not connected")
    end

    def write(slice : Bytes) : Nil
      raise IO::Error.new("Socket is not connected")
    end

    def close : Nil
      return if @closed.swap(true, :acquire_release)
      release unless @connected.get(:acquire)
    end

    def closed? : Bool
      @closed.get(:acquire)
    end

    private def release : Nil
      @gateway.unbind_tcp_client(@local_addr) unless @released.swap(true, :acquire_release)
    end

    # As by a real network, a wildcard address is replaced by the one of the
    # interface the connection leaves from.
    private def source_address : ::Socket::IPAddress
      case @local_addr.address
      when "0.0.0.0" then ::Socket::IPAddress.new("127.0.0.1", @local_addr.port)
      when "::"      then ::Socket::IPAddress.new("::1", @local_addr.port)
      else                @local_addr
      end
    end
  end
end
