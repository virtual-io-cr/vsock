require "./provider"
require "./socket"
require "./socket_proxy"
require "./network"
require "./context"
require "./providers/system"
require "./providers/memory"
require "./providers/delegating_provider"
require "./providers/filtering"
require "./providers/logging"
require "./providers/latency"
require "./providers/custom_resolver"

# Virtual UDP networking subsystem (`VSock::UDP::Network`, `Socket`, `Context`,
# and concrete/middleware `Providers`).
#
# ```
# udp = VSock::UDP.memory
# receiver = udp.socket.new
# receiver.bind("127.0.0.1", 5000)
#
# sender = udp.socket.new
# sender.send("hello", to: Socket::IPAddress.new("127.0.0.1", 5000))
# msg, _from = receiver.receive
# msg # => "hello"
#
# sender.close
# receiver.close
# ```
module VSock::UDP
  # Creates a `Network` backed by real OS UDP sockets (`Providers::System`).
  def self.system : Network
    Network.new(Providers::System.new)
  end

  # Creates an isolated in-memory `Network` backed by `Providers::Memory`.
  def self.memory : Network
    Network.new(Providers::Memory.new)
  end

  # Creates an in-memory `Network` attached to `gateway` for cross-protocol coordination.
  def self.memory(gateway : VSock::Memory::Gateway) : Network
    Network.new(Providers::Memory.new(gateway))
  end
end
