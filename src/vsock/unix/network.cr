module VSock::Unix
  # Network coordinator that holds provider + proxies.
  # Provides access to socket and server creation through proxies.
  class Network
    getter provider : Provider
    getter socket : SocketProxy
    getter server : ServerProxy

    def initialize(@provider : Provider)
      @socket = SocketProxy.new(@provider)
      @server = ServerProxy.new(@provider)
    end
  end
end
