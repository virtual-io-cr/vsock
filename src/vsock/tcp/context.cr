require "sync/rw_lock"

module VSock::TCP
  # Context mixin for transparent socket replacement.
  # Include this module to shadow ::TCPSocket and ::TCPServer with virtual types.
  module Context
    macro included
      @@_tcp : VSock::TCP::Network?
      @@_tcp_lock = Sync::RWLock.new
      @@_tcp_fibers = {} of Fiber => VSock::TCP::Network

      # Accessor checks fiber-local override first, then class default, then system provider.
      def self.tcp : VSock::TCP::Network
        @@_tcp_lock.read do
          if net = @@_tcp_fibers[Fiber.current]?
            return net
          end
          if net = @@_tcp
            return net
          end
        end
        VSock::TCP.system
      end

      def self.tcp=(network : VSock::TCP::Network)
        @@_tcp_lock.write do
          @@_tcp = network
        end
      end

      # Scoped fiber-local provider override (automatically cleaned up on block exit).
      def self.with_tcp(network : VSock::TCP::Network, &)
        fiber = Fiber.current
        previous = @@_tcp_lock.write do
          prev = @@_tcp_fibers[fiber]?
          @@_tcp_fibers[fiber] = network
          prev
        end
        begin
          yield
        ensure
          @@_tcp_lock.write do
            if previous
              @@_tcp_fibers[fiber] = previous
            else
              @@_tcp_fibers.delete(fiber)
            end
          end
        end
      end

      # Shadow ::TCPSocket
      module TCPSocket
        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          {{ @type }}.tcp.socket.new(family)
        end

        def self.new(host : String, port : Int32,
                     dns_timeout : Time::Span? = nil,
                     connect_timeout : Time::Span? = nil)
          {{ @type }}.tcp.socket.new(host, port, dns_timeout, connect_timeout)
        end

        def self.open(host : String, port : Int32,
                      dns_timeout : Time::Span? = nil,
                      connect_timeout : Time::Span? = nil,
                      &block : VSock::TCP::Socket ->)
          {{ @type }}.tcp.socket.open(host, port, dns_timeout, connect_timeout, &block)
        end
      end

      # Shadow ::TCPServer
      module TCPServer
        def self.new(host : String, port : Int32,
                     backlog : Int32 = ::Socket::SOMAXCONN,
                     dns_timeout : Time::Span? = nil,
                     reuse_port : Bool = false)
          {{ @type }}.tcp.server.new(host, port, backlog, dns_timeout, reuse_port)
        end

        def self.new(port : Int32,
                     backlog : Int32 = ::Socket::SOMAXCONN,
                     reuse_port : Bool = false)
          {{ @type }}.tcp.server.new(port, backlog, reuse_port)
        end

        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          {{ @type }}.tcp.server.new(family)
        end

        def self.open(host : String, port : Int32,
                      backlog : Int32 = ::Socket::SOMAXCONN,
                      dns_timeout : Time::Span? = nil,
                      reuse_port : Bool = false,
                      &block : VSock::TCP::Server ->)
          {{ @type }}.tcp.server.open(host, port, backlog, dns_timeout, reuse_port, &block)
        end

        def self.open(port : Int32,
                      backlog : Int32 = ::Socket::SOMAXCONN,
                      reuse_port : Bool = false,
                      &block : VSock::TCP::Server ->)
          {{ @type }}.tcp.server.open(port, backlog, reuse_port, &block)
        end
      end
    end
  end
end
