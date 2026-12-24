module VSock::TCP
  # Proxy for TCPServer static methods.
  # Composes Provider primitives into Crystal's convenience API.
  class ServerProxy
    @provider : Provider

    # Creates a `ServerProxy` backed by `provider`.
    def initialize(@provider : Provider)
    end

    # TCPServer.new(family) - create unbound server
    def new(family : ::Socket::Family = ::Socket::Family::INET) : Server
      Server.new(@provider)
    end

    # TCPServer.new(host, port, ...) - convenience: resolve + bind
    def new(host : String, port : Int32,
            backlog : Int32 = ::Socket::SOMAXCONN,
            dns_timeout : Time::Span? = nil,
            reuse_port : Bool = false) : Server
      addresses = @provider.resolve(host)
      raise ::Socket::Error.new("Could not resolve #{host}") if addresses.empty?

      resolved = addresses.first
      addr = ::Socket::IPAddress.new(resolved.address, port)
      listener_io = @provider.bind(addr, backlog, reuse_port)

      # Determine actual local address from IO if possible (supports port-0 ephemeral binds)
      local_addr = if listener_io.is_a?(::TCPServer)
                     listener_io.local_address
                   elsif listener_io.is_a?(VSock::Memory::Gateway::VirtualTCPListener)
                     listener_io.address
                   else
                     addr
                   end

      Server.new(@provider, listener_io, local_addr)
    end

    # TCPServer.new(port) - listen on all interfaces
    def new(port : Int32,
            backlog : Int32 = ::Socket::SOMAXCONN,
            reuse_port : Bool = false) : Server
      new("0.0.0.0", port, backlog, nil, reuse_port)
    end

    # TCPServer.open(host, port, ...) - convenience with auto-close
    def open(host : String, port : Int32,
             backlog : Int32 = ::Socket::SOMAXCONN,
             dns_timeout : Time::Span? = nil,
             reuse_port : Bool = false,
             & : Server ->) : Nil
      server = new(host, port, backlog, dns_timeout, reuse_port)
      begin
        yield server
      ensure
        server.close
      end
    end

    # TCPServer.open(port, ...) - convenience with auto-close on all interfaces
    def open(port : Int32,
             backlog : Int32 = ::Socket::SOMAXCONN,
             reuse_port : Bool = false,
             &block : Server ->) : Nil
      open("0.0.0.0", port, backlog, nil, reuse_port, &block)
    end
  end
end
