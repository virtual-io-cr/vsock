require "../../middleware/filtering"

module VSock::TCP::Providers
  # Filtering middleware for TCP connections.
  # Blocks connections based on host/port rules.
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    def initialize(inner : Provider)
      super(inner)
    end

    def initialize(inner : Provider, & : Filtering ->)
      super(inner)
      yield self
    end

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      check_host!(addr.address)
      check_port!(addr.port)
      super
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      check_port!(addr.port)
      super
    end
  end
end
