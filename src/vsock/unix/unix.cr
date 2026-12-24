require "./provider"
require "./socket"
require "./server"
require "./socket_proxy"
require "./server_proxy"
require "./network"
require "./context"
require "./providers/system"
require "./providers/memory"
require "./providers/delegating_provider"
require "./providers/filtering"
require "./providers/logging"
require "./providers/latency"

# Virtual Unix domain socket subsystem (`VSock::Unix::Network`, `Socket`,
# `Server`, `Context`, and concrete/middleware `Providers`).
#
# ```
# unix = VSock::Unix.memory
# server = unix.server.new("/tmp/app.sock")
# client = unix.socket.new("/tmp/app.sock")
# peer = server.accept
# client.puts "hello"
# peer.gets # => "hello"
# client.close
# peer.close
# server.close
# ```
module VSock::Unix
  # Creates a `Network` backed by real OS Unix domain sockets (`Providers::System`).
  def self.system : Network
    Network.new(Providers::System.new)
  end

  # Creates an isolated in-memory `Network` backed by `Providers::Memory`
  # (no filesystem or OS socket I/O).
  def self.memory : Network
    Network.new(Providers::Memory.new)
  end

  # Creates an in-memory `Network` attached to `gateway` for cross-protocol coordination.
  def self.memory(gateway : VSock::Memory::Gateway) : Network
    Network.new(Providers::Memory.new(gateway))
  end
end
