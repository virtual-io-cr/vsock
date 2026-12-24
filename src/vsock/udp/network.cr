module VSock::UDP
  # Network coordinator holding a UDP `Provider` along with its `SocketProxy`.
  #
  # ```
  # udp = VSock::UDP::Network.new(VSock::UDP::Providers::Memory.new)
  # sock = udp.socket.new("127.0.0.1", 0)
  # sock.close
  # ```
  class Network
    # Underlying UDP provider backing this network.
    getter provider : Provider

    # Proxy for creating and opening virtual UDP sockets (`VSock::UDP::Socket`).
    getter socket : SocketProxy

    # Creates a new UDP network coordinator backed by `provider`.
    def initialize(@provider : Provider)
      @socket = SocketProxy.new(@provider)
    end
  end
end
