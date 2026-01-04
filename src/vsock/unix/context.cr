module VSock::Unix
  # Context mixin for transparent socket replacement.
  # Include this module to shadow ::UNIXSocket and ::UNIXServer with virtual types.
  module Context
    macro included
      @@_unix : VSock::Unix::Network?

      # Accessor defaults to system provider (unchanged behavior)
      def self.unix : VSock::Unix::Network
        @@_unix ||= VSock::Unix.system
      end

      def self.unix=(network : VSock::Unix::Network)
        @@_unix = network
      end

      # Shadow ::UNIXSocket
      module UNIXSocket
        def self.new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM)
          unix.socket.new(path, type)
        end

        def self.open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, &block : VSock::Unix::Socket ->)
          unix.socket.open(path, type, &block)
        end

        def self.pair(type : ::Socket::Type = ::Socket::Type::STREAM)
          unix.socket.pair(type)
        end

        def self.pair(type : ::Socket::Type = ::Socket::Type::STREAM, &block : VSock::Unix::Socket, VSock::Unix::Socket ->)
          unix.socket.pair(type, &block)
        end
      end

      # Shadow ::UNIXServer
      module UNIXServer
        def self.new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128)
          unix.server.new(path, type, backlog)
        end

        def self.open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128, &block : VSock::Unix::Server ->)
          unix.server.open(path, type, backlog, &block)
        end
      end
    end
  end
end
