require "sync/rw_lock"

module VSock::Unix
  # Context mixin for transparent socket replacement.
  # Include this module to shadow ::UNIXSocket and ::UNIXServer with virtual types.
  module Context
    macro included
      @@_unix : VSock::Unix::Network?
      @@_unix_lock = Sync::RWLock.new
      @@_unix_fibers = {} of Fiber => VSock::Unix::Network

      # Accessor checks fiber-local override first, then class default, then system provider.
      def self.unix : VSock::Unix::Network
        @@_unix_lock.read do
          if net = @@_unix_fibers[Fiber.current]?
            return net
          end
          if net = @@_unix
            return net
          end
        end
        VSock::Unix.system
      end

      def self.unix=(network : VSock::Unix::Network)
        @@_unix_lock.write do
          @@_unix = network
        end
      end

      # Scoped fiber-local provider override (automatically cleaned up on block exit).
      def self.with_unix(network : VSock::Unix::Network, &)
        fiber = Fiber.current
        previous = @@_unix_lock.write do
          prev = @@_unix_fibers[fiber]?
          @@_unix_fibers[fiber] = network
          prev
        end
        begin
          yield
        ensure
          @@_unix_lock.write do
            if previous
              @@_unix_fibers[fiber] = previous
            else
              @@_unix_fibers.delete(fiber)
            end
          end
        end
      end

      # Shadow ::UNIXSocket
      module UNIXSocket
        def self.new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM)
          {{ @type }}.unix.socket.new(path, type)
        end

        def self.open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, &block : VSock::Unix::Socket ->)
          {{ @type }}.unix.socket.open(path, type, &block)
        end

        def self.pair(type : ::Socket::Type = ::Socket::Type::STREAM)
          {{ @type }}.unix.socket.pair(type)
        end

        def self.pair(type : ::Socket::Type = ::Socket::Type::STREAM, &block : VSock::Unix::Socket, VSock::Unix::Socket ->)
          {{ @type }}.unix.socket.pair(type, &block)
        end
      end

      # Shadow ::UNIXServer
      module UNIXServer
        def self.new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128)
          {{ @type }}.unix.server.new(path, type, backlog)
        end

        def self.open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128, &block : VSock::Unix::Server ->)
          {{ @type }}.unix.server.open(path, type, backlog, &block)
        end
      end
    end
  end
end
