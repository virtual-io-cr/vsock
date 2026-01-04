module VSock::UDP
  # Context mixin for transparent socket replacement.
  # Include this module to shadow ::UDPSocket with virtual type.
  module Context
    macro included
      @@_udp : VSock::UDP::Network?

      # Accessor defaults to system provider (unchanged behavior)
      def self.udp : VSock::UDP::Network
        @@_udp ||= VSock::UDP.system
      end

      def self.udp=(network : VSock::UDP::Network)
        @@_udp = network
      end

      # Shadow ::UDPSocket
      module UDPSocket
        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          udp.socket.new(family)
        end

        def self.open(family : ::Socket::Family = ::Socket::Family::INET, &block : VSock::UDP::Socket ->)
          udp.socket.open(family, &block)
        end
      end
    end
  end
end
