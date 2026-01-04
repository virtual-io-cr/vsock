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

module VSock::Unix
  # Create a system network that uses real Crystal sockets
  def self.system : Network
    Network.new(Providers::System.new)
  end

  # Create an in-memory network for testing (no actual file system I/O)
  def self.memory : Network
    Network.new(Providers::Memory.new)
  end

  # Create an in-memory network with a specific gateway for cross-category coordination
  def self.memory(gateway : VSock::Memory::Gateway) : Network
    Network.new(Providers::Memory.new(gateway))
  end
end
