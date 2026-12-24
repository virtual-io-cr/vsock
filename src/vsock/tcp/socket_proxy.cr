module VSock::TCP
  # Proxy for TCPSocket static methods.
  # Composes Provider primitives into Crystal's convenience API.
  class SocketProxy
    @provider : Provider

    # Creates a `SocketProxy` backed by `provider`.
    def initialize(@provider : Provider)
    end

    # TCPSocket.new(family) - create unconnected socket
    def new(family : ::Socket::Family = ::Socket::Family::INET) : Socket
      Socket.new(@provider)
    end

    # TCPSocket.new(host, port, ...) - convenience: resolve + connect
    # Iterates through all resolved addresses on connect failure, raising the last error if all fail.
    def new(host : String, port : Int32,
            dns_timeout : Time::Span? = nil,
            connect_timeout : Time::Span? = nil) : Socket
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?

      last_error : Exception? = nil
      io : IO? = nil
      connected_addr : ::Socket::IPAddress? = nil

      addresses.each do |resolved|
        addr = ::Socket::IPAddress.new(resolved.address, port)
        begin
          io = @provider.connect(addr, connect_timeout)
          connected_addr = addr
          break
        rescue ex : Middleware::ConnectionDenied
          raise ex
        rescue ex
          last_error = ex
        end
      end

      if io.nil? || connected_addr.nil?
        raise(last_error || ::Socket::Error.new("Could not connect to #{host}:#{port}"))
      end

      # Determine local address from IO if possible
      local_addr = if io.is_a?(::TCPSocket)
                     io.local_address
                   elsif io.responds_to?(:local_addr)
                     io.local_addr
                   end

      remote_addr = if io.responds_to?(:remote_addr)
                      io.remote_addr
                    else
                      connected_addr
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
