require "../../middleware/latency"

module VSock::TCP::Providers
  # Latency middleware for TCP connections.
  # Injects artificial delays for testing.
  class Latency < DelegatingProvider
    include Middleware::LatencyCore

    def initialize(inner : Provider,
                   @connect_delay : Time::Span = 0.milliseconds,
                   @resolve_delay : Time::Span = 0.milliseconds,
                   @accept_delay : Time::Span = 0.milliseconds)
      super(inner)
    end

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      apply_connect_delay
      super
    end

    def accept(listener : IO) : IO
      apply_accept_delay
      super
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      apply_resolve_delay
      super
    end
  end
end
