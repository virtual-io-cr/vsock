require "./tcp/tcp"
require "./udp/udp"
require "./unix/unix"

module VSock
  # Combined context mixin for transparent socket replacement.
  # Include this module to shadow all socket types (TCP, UDP, Unix) with virtual types.
  #
  # ## Example
  #
  # ```
  # class MyApp
  #   include VSock::Context
  #
  #   # Configure providers (defaults to system)
  #   self.tcp = VSock::TCP.memory
  #   self.udp = VSock::UDP.memory
  #   self.unix = VSock::Unix.memory
  #
  #   def run
  #     # These use the virtual types through the configured providers
  #     socket = TCPSocket.new("example.com", 80)
  #     server = TCPServer.new("0.0.0.0", 8080)
  #     udp = UDPSocket.new
  #     unix = UNIXSocket.new("/tmp/app.sock")
  #   end
  # end
  # ```
  #
  # ## Shared Gateway for Integration Tests
  #
  # ```
  # class IntegrationTest
  #   include VSock::Context
  #
  #   gateway = VSock::Memory::Gateway.new
  #   self.tcp = VSock::TCP.memory(gateway)
  #   self.udp = VSock::UDP.memory(gateway)
  #   self.unix = VSock::Unix.memory(gateway)
  #
  #   def test_cross_protocol
  #     # TCP, UDP, and Unix all share the same virtual network
  #   end
  # end
  # ```
  module Context
    macro included
      include VSock::TCP::Context
      include VSock::UDP::Context
      include VSock::Unix::Context
    end
  end
end
