module VSock::Unix::Providers
  # System provider that uses real Crystal sockets.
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
  end
end
