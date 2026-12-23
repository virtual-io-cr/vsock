require "../../middleware/filtering"

module VSock::Unix::Providers
  # Filtering middleware for blocking/allowlisting Unix socket paths.
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    def initialize(inner : Provider)
      super(inner)
    end

    def initialize(inner : Provider, & : Filtering ->)
      super(inner)
      yield self
    end

    def connect(path : String, type : ::Socket::Type) : IO
      check_path!(path)
      super
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      check_path!(path)
      super
    end

    def send(socket : IO, message : Bytes, to addr : ::Socket::UNIXAddress) : Int32
      check_path!(addr.path)
      super
    end
  end
end
