module VSock::Unix::Providers
  # System Unix domain socket provider delegating to Crystal's real
  # `::UNIXSocket` and `::UNIXServer`.
  #
  # ```
  # unix = VSock::Unix::Network.new(VSock::Unix::Providers::System.new)
  # ```
  class System < Provider
    def connect(path : String, type : ::Socket::Type) : IO
      ::UNIXSocket.new(path, type)
    end

    def pair(type : ::Socket::Type) : {IO, IO}
      ::UNIXSocket.pair(type)
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      ::UNIXServer.new(path, type, backlog)
    end

    def accept(listener : IO) : IO
      listener.as(::UNIXServer).accept
    end

    def accept?(listener : IO) : IO?
      listener.as(::UNIXServer).accept?
    end

    def send(socket : IO, message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      socket.as(::UNIXSocket).send(message, to: addr)
    end
  end
end
