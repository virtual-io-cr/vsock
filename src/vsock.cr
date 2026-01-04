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

# VSock - Virtual Socket abstraction for Crystal
#
# Provides a pluggable socket provider system that allows:
# - Testing with mock in-memory sockets
# - Sandboxing with restricted providers
# - Flexible network I/O routing
#
# Similar to VFS (Virtual File System), VSock provides an abstraction layer
# over Crystal's socket types, enabling provider swapping without changing
# application code.
#
# ## New Category-Based API (Recommended)
#
# ```
# # Use the Context mixin for transparent replacement
# class MyApp
#   include VSock::Context
#
#   # Configure providers (defaults to system)
#   self.tcp = VSock::TCP.memory # Use memory for testing
#
#   def run
#     # TCPSocket here uses the configured provider
#     socket = TCPSocket.new("example.com", 80)
#   end
# end
#
# # Or use categories directly
# tcp = VSock::TCP.system
# socket = tcp.socket.new("example.com", 80)
#
# # Middleware stacking
# provider = VSock::TCP::Providers::Logging.new(
#   VSock::TCP::Providers::Filtering.new(
#     VSock::TCP::Providers::Memory.new
#   )
# )
# tcp = VSock::TCP::Network.new(provider)
# ```
module VSock
  VERSION = "0.1.0"

  # Legacy unified provider API removed.
end
