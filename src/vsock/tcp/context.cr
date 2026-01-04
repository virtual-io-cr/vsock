module VSock::TCP
  # Context mixin for transparent socket replacement.
  # Include this module to shadow ::TCPSocket and ::TCPServer with virtual types.
  module Context
    macro included
      @@_tcp : VSock::TCP::Network?

      # Accessor defaults to system provider (unchanged behavior)
      def self.tcp : VSock::TCP::Network
        @@_tcp ||= VSock::TCP.system
      end

      def self.tcp=(network : VSock::TCP::Network)
        @@_tcp = network
      end

      # Shadow ::TCPSocket
      module TCPSocket
        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          tcp.socket.new(family)
        end

        def self.new(host : String, port : Int32,
                     dns_timeout : Time::Span? = nil,
                     connect_timeout : Time::Span? = nil)
          tcp.socket.new(host, port, dns_timeout, connect_timeout)
        end

        def self.open(host : String, port : Int32,
                      dns_timeout : Time::Span? = nil,
                      connect_timeout : Time::Span? = nil,
                      &block : VSock::TCP::Socket ->)
          tcp.socket.open(host, port, dns_timeout, connect_timeout, &block)
        end
      end

      # Shadow ::TCPServer
      module TCPServer
        def self.new(host : String, port : Int32,
                     backlog : Int32 = ::Socket::SOMAXCONN,
                     dns_timeout : Time::Span? = nil,
                     reuse_port : Bool = false)
          tcp.server.new(host, port, backlog, dns_timeout, reuse_port)
        end

        def self.new(port : Int32,
                     backlog : Int32 = ::Socket::SOMAXCONN,
                     reuse_port : Bool = false)
          tcp.server.new(port, backlog, reuse_port)
        end

        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          tcp.server.new(family)
        end

        def self.open(host : String, port : Int32,
                      backlog : Int32 = ::Socket::SOMAXCONN,
                      dns_timeout : Time::Span? = nil,
                      reuse_port : Bool = false,
                      &block : VSock::TCP::Server ->)
          tcp.server.open(host, port, backlog, dns_timeout, reuse_port, &block)
        end

        def self.open(port : Int32,
                      backlog : Int32 = ::Socket::SOMAXCONN,
                      reuse_port : Bool = false,
                      &block : VSock::TCP::Server ->)
          tcp.server.open(port, backlog, reuse_port, &block)
        end
      end
    end
  end
end
