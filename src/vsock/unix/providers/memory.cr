require "../../memory/gateway"

module VSock::Unix::Providers
  # In-memory Unix domain socket provider backed by `VSock::Memory::Gateway`
  # (no filesystem or OS socket access).
  #
  # ```
  # gateway = VSock::Memory::Gateway.new
  # unix = VSock::Unix::Network.new(VSock::Unix::Providers::Memory.new(gateway))
  # ```
  class Memory < Provider
    @gateway : VSock::Memory::Gateway

    # Creates an in-memory Unix domain provider backed by `gateway` (or a new isolated gateway).
    def initialize(@gateway : VSock::Memory::Gateway = VSock::Memory::Gateway.new)
    end

    # Returns the `VSock::Memory::Gateway` routing virtual Unix connections for this provider.
    getter gateway : VSock::Memory::Gateway

    def connect(path : String, type : ::Socket::Type) : IO
      client_io, _ = @gateway.connect_unix(path)
      client_io
    end

    def pair(type : ::Socket::Type) : {IO, IO}
      @gateway.create_unix_pair
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      @gateway.bind_unix(path, backlog)
    end

    def accept(listener : IO) : IO
      listener.as(VSock::Memory::Gateway::VirtualUnixListener).accept
    end

    def accept?(listener : IO) : IO?
      listener.as(VSock::Memory::Gateway::VirtualUnixListener).accept?
    end

    def send(socket : IO, message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      raise ::Socket::Error.new("DGRAM send not supported on virtual socket")
    end
  end
end
