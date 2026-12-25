require "../../middleware/latency"

module VSock::TCP::Providers
  # Latency injection middleware for TCP connections.
  #
  # Sleeps for the configured `connect_delay`, `resolve_delay`, and
  # `accept_delay` durations before delegating to the inner provider.
  #
  # ```
  # provider = VSock::TCP::Providers::Latency.new(
  #   VSock::TCP::Providers::Memory.new,
  #   connect_delay: 50.milliseconds,
  #   resolve_delay: 25.milliseconds,
  # )
  # tcp = VSock::TCP::Network.new(provider)
  # ```
  class Latency < DelegatingProvider
    include Middleware::LatencyCore

    # Wraps `inner` and injects optional delays before `#connect`, `#resolve`, and `#accept`.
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

    def bind_client(local_address : ::Socket::IPAddress) : IO
      @inner.bind_client(local_address)
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      apply_connect_delay
      @inner.connect_client(client, addr, timeout)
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
