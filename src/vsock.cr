require "socket"

# New category-based API
require "./vsock/middleware/filtering"
require "./vsock/middleware/logging"
require "./vsock/middleware/latency"
require "./vsock/middleware/resolver"
require "./vsock/memory/shared_buffer"
require "./vsock/memory/linked_socket"
require "./vsock/memory/gateway"
require "./vsock/tcp/tcp"
require "./vsock/udp/udp"
require "./vsock/unix/unix"
require "./vsock/context"

# VSock - Virtual Socket abstraction for Crystal.
#
# Provides a pluggable, sandbox-hardened socket provider system for TCP, UDP,
# and Unix domain sockets that allows:
# - Testing with in-memory virtual sockets (`VSock::TCP.memory`, `VSock::UDP.memory`, `VSock::Unix.memory`)
# - Sandboxing with CIDR/IP/hostname/port/Unix-path filtering middleware
# - Flexible network observability and simulation (logging, latency, custom DNS)
#
# ## Category-Based API
#
# ```
# require "vsock"
#
# # Use the Context mixin for transparent replacement
# class MyApp
#   include VSock::Context
#
#   # Configure class-level default (defaults to system)
#   self.tcp = VSock::TCP.memory
#
#   def run
#     server = TCPServer.new("127.0.0.1", 0)
#     client = TCPSocket.new("127.0.0.1", server.local_address.port)
#     peer = server.accept
#     client.puts "hello"
#     peer.gets # => "hello"
#     client.close
#     peer.close
#     server.close
#   end
# end
#
# # Or use categories directly
# tcp = VSock::TCP.system
# socket = tcp.socket.new("example.com", 80)
# socket.close
#
# # Middleware stacking
# provider = VSock::TCP::Providers::Logging.new(
#   VSock::TCP::Providers::Filtering.new(
#     VSock::TCP::Providers::Memory.new
#   ) do |filter|
#     filter.block_private_networks!
#     filter.block_port(25)
#   end
# )
# tcp = VSock::TCP::Network.new(provider)
# ```
module VSock
  # Shard version string.
  VERSION = "0.1.0"
end
