require "sync/rw_lock"

module VSock::UDP
  # Context mixin for transparent UDP socket replacement.
  #
  # Including `VSock::UDP::Context` shadows `::UDPSocket` and adds `self.udp`,
  # `self.udp=`, and fiber-local `self.with_udp`.
  #
  # ```
  # class Emitter
  #   include VSock::UDP::Context
  #
  #   def self.emit(port : Int32)
  #     UDPSocket.open { |s| s.send("ping", to: Socket::IPAddress.new("127.0.0.1", port)) }
  #   end
  # end
  #
  # Emitter.with_udp(VSock::UDP.memory) do
  #   rx = Emitter::UDPSocket.new
  #   rx.bind("127.0.0.1", 0)
  #   Emitter.emit(rx.local_address.port)
  #   msg, _ = rx.receive
  #   msg # => "ping"
  #   rx.close
  # end
  # ```
  module Context
    macro included
      @@_udp : VSock::UDP::Network?
      @@_udp_lock = Sync::RWLock.new
      @@_udp_fibers = {} of Fiber => VSock::UDP::Network

      # Accessor checks fiber-local override first, then class default, then system provider.
      def self.udp : VSock::UDP::Network
        @@_udp_lock.read do
          if net = @@_udp_fibers[Fiber.current]?
            return net
          end
          if net = @@_udp
            return net
          end
        end
        VSock::UDP.system
      end

      def self.udp=(network : VSock::UDP::Network)
        @@_udp_lock.write do
          @@_udp = network
        end
      end

      # Scoped fiber-local provider override (automatically cleaned up on block exit).
      def self.with_udp(network : VSock::UDP::Network, &)
        fiber = Fiber.current
        previous = @@_udp_lock.write do
          prev = @@_udp_fibers[fiber]?
          @@_udp_fibers[fiber] = network
          prev
        end
        begin
          yield
        ensure
          @@_udp_lock.write do
            if previous
              @@_udp_fibers[fiber] = previous
            else
              @@_udp_fibers.delete(fiber)
            end
          end
        end
      end

      # Shadow ::UDPSocket
      module UDPSocket
        def self.new(family : ::Socket::Family = ::Socket::Family::INET)
          {{ @type }}.udp.socket.new(family)
        end

        def self.open(family : ::Socket::Family = ::Socket::Family::INET, &block : VSock::UDP::Socket ->)
          {{ @type }}.udp.socket.open(family, &block)
        end
      end
    end
  end
end
