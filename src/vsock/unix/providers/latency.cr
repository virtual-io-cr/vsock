require "../../middleware/latency"

module VSock::Unix::Providers
  # Latency simulation middleware for testing.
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
