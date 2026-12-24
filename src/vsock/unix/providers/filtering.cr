require "../../middleware/filtering"

module VSock::Unix::Providers
  # Filtering middleware for Unix domain socket path sandboxing.
  #
  # Enforces canonicalized `#block_path`, `#allow_only_paths`, and
  # `#allow_only_path_prefixes` rules on `#connect`, `#bind`, and `#send`.
  #
  # ```
  # provider = VSock::Unix::Providers::Filtering.new(VSock::Unix::Providers::Memory.new) do |f|
  #   f.allow_only_path_prefixes("/tmp/sandbox")
  #   f.block_path("/tmp/sandbox/admin.sock")
  # end
  # unix = VSock::Unix::Network.new(provider)
  # ```
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    # Wraps `inner` with an initially empty set of Unix socket path filtering rules.
    def initialize(inner : Provider)
      super(inner)
    end

    # Wraps `inner` and yields `self` to configure blocked or allowlisted socket paths.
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
