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
require "./providers/custom_resolver"

# Virtual TCP networking subsystem (`VSock::TCP::Network`, `Socket`, `Server`,
# `Context`, and concrete/middleware `Providers`).
#
# ```
# tcp = VSock::TCP.memory
# server = tcp.server.new("127.0.0.1", 0)
# client = tcp.socket.new("127.0.0.1", server.local_address.port)
# peer = server.accept
# client.puts "hello"
# peer.gets # => "hello"
# client.close
# peer.close
# server.close
# ```
module VSock::TCP
  # Creates a `Network` backed by real OS TCP sockets (`Providers::System`).
  def self.system : Network
    Network.new(Providers::System.new)
  end

  # Creates an isolated in-memory `Network` backed by `Providers::Memory`
  # (no OS network I/O).
  def self.memory : Network
    Network.new(Providers::Memory.new)
  end

  # Creates an in-memory `Network` attached to `gateway` so multiple networks
  # or protocols can communicate on the same virtual network.
  def self.memory(gateway : VSock::Memory::Gateway) : Network
    Network.new(Providers::Memory.new(gateway))
  end
end
