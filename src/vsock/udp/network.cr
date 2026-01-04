module VSock::UDP
  # Network coordinator that holds provider + proxy.
  # Provides access to socket creation through proxy.
  class Network
    getter provider : Provider
    getter socket : SocketProxy

    def initialize(@provider : Provider)
      @socket = SocketProxy.new(@provider)
    end
  end
end
