require "../../middleware/latency"

module VSock::Unix::Providers
  # Latency injection middleware for Unix domain socket operations.
  #
  # ```
  # provider = VSock::Unix::Providers::Latency.new(VSock::Unix::Providers::Memory.new)
  # provider.connect_delay = 10.milliseconds
  # unix = VSock::Unix::Network.new(provider)
  # ```
  class Latency < DelegatingProvider
    include Middleware::LatencyCore

    def connect(path : String, type : ::Socket::Type) : IO
      apply_connect_delay
      super
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      apply_connect_delay
      super
    end

    def accept(listener : IO) : IO
      apply_operation_delay
      super
    end
  end
end
