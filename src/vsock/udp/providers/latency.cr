require "../../middleware/latency"

module VSock::UDP::Providers
  # Latency simulation middleware for testing.
  class Latency < DelegatingProvider
    include Middleware::LatencyCore

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      apply_connect_delay
      super
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      apply_operation_delay
      super
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      apply_operation_delay
      super
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      apply_resolve_delay
      super
    end
  end
end
