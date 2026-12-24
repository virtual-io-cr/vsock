require "./tcp/tcp"
require "./udp/udp"
require "./unix/unix"

module VSock
  # Combined context mixin for transparent socket replacement.
  #
  # Including `VSock::Context` shadows `::TCPSocket`, `::TCPServer`,
  # `::UDPSocket`, `::UNIXSocket`, and `::UNIXServer` inside the including
  # scope, and adds class-level defaults (`self.tcp=`, `self.udp=`, `self.unix=`)
  # plus fiber-local overrides (`with_tcp`, `with_udp`, `with_unix`).
  #
  # ## Basic Example
  #
  # ```
  # class MyApp
  #   include VSock::Context
  #
  #   # Configure class-level defaults (defaults to system)
  #   self.tcp = VSock::TCP.memory
  #   self.udp = VSock::UDP.memory
  #   self.unix = VSock::Unix.memory
  #
  #   def run
  #     server = TCPServer.new("127.0.0.1", 0)
  #     client = TCPSocket.new("127.0.0.1", server.local_address.port)
  #     udp = UDPSocket.new
  #     unix_server = UNIXServer.new("/tmp/app.sock")
  #     unix_client = UNIXSocket.new("/tmp/app.sock")
  #     client.close
  #     server.close
  #     udp.close
  #     unix_client.close
  #     unix_server.close
  #   end
  # end
  # ```
  #
  # ## Fiber-Local Override with Shared Gateway
  #
  # ```
  # class IntegrationTest
  #   include VSock::Context
  #
  #   def self.run_isolated
  #     gateway = VSock::Memory::Gateway.new
  #     with_tcp(VSock::TCP.memory(gateway)) do
  #       with_udp(VSock::UDP.memory(gateway)) do
  #         with_unix(VSock::Unix.memory(gateway)) do
  #           # TCP, UDP, and Unix all share the same virtual network in this fiber
  #         end
  #       end
  #     end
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
