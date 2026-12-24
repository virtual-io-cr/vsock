module VSock::TCP
  # Network coordinator holding a TCP `Provider` along with its `SocketProxy`
  # and `ServerProxy` entry points.
  #
  # ```
  # tcp = VSock::TCP::Network.new(VSock::TCP::Providers::Memory.new)
  # server = tcp.server.new("127.0.0.1", 0)
  # client = tcp.socket.new("127.0.0.1", server.local_address.port)
  # client.close
  # server.close
  # ```
  class Network
    # Underlying TCP provider backing this network.
    getter provider : Provider

    # Proxy for creating and opening virtual TCP client sockets (`VSock::TCP::Socket`).
    getter socket : SocketProxy

    # Proxy for creating and opening virtual TCP servers (`VSock::TCP::Server`).
    getter server : ServerProxy

    # Creates a new TCP network coordinator backed by `provider`.
    def initialize(@provider : Provider)
      @socket = SocketProxy.new(@provider)
      @server = ServerProxy.new(@provider)
    end
  end
end
