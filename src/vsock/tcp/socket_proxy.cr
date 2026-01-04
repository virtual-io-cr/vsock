module VSock::TCP
  # Proxy for TCPSocket static methods.
  # Composes Provider primitives into Crystal's convenience API.
  class SocketProxy
    @provider : Provider

    def initialize(@provider : Provider)
    end

    # TCPSocket.new(family) - create unconnected socket
    def new(family : ::Socket::Family = ::Socket::Family::INET) : Socket
      Socket.new(@provider)
    end

    # TCPSocket.new(host, port, ...) - convenience: resolve + connect
    def new(host : String, port : Int32,
            dns_timeout : Time::Span? = nil,
            connect_timeout : Time::Span? = nil) : Socket
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?

      # Use first resolved address
      resolved = addresses.first
      addr = ::Socket::IPAddress.new(resolved.address, port)

      io = @provider.connect(addr, connect_timeout)

      # Determine local address from IO if possible
      local_addr = if io.is_a?(::TCPSocket)
                     io.local_address
                   elsif io.responds_to?(:local_addr)
                     io.local_addr
                   end

      remote_addr = if io.responds_to?(:remote_addr)
                      io.remote_addr
                    else
                      addr
                    end

      Socket.new(@provider, io, local_addr, remote_addr)
    end

    # TCPSocket.open - convenience with auto-close
    def open(host : String, port : Int32,
             dns_timeout : Time::Span? = nil,
             connect_timeout : Time::Span? = nil,
             & : Socket ->) : Nil
      socket = new(host, port, dns_timeout, connect_timeout)
      begin
        yield socket
      ensure
        socket.close
      end
    end
  end
end
