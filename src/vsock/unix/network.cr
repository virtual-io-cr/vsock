module VSock::Unix
  # Network coordinator holding a Unix domain `Provider` along with its
  # `SocketProxy` and `ServerProxy` entry points.
  #
  # ```
  # unix = VSock::Unix::Network.new(VSock::Unix::Providers::Memory.new)
  # left, right = unix.socket.pair
  # left.close
  # right.close
  # ```
  class Network
    # Underlying Unix domain socket provider backing this network.
    getter provider : Provider

    # Proxy for connecting or creating pairs of virtual Unix sockets (`VSock::Unix::Socket`).
    getter socket : SocketProxy

    # Proxy for creating and opening virtual Unix servers (`VSock::Unix::Server`).
    getter server : ServerProxy

    # Creates a new Unix network coordinator backed by `provider`.
    def initialize(@provider : Provider)
      @socket = SocketProxy.new(@provider)
      @server = ServerProxy.new(@provider)
    end
  end
end
