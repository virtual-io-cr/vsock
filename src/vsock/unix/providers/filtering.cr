require "../../middleware/filtering"

module VSock::Unix::Providers
  # Filtering middleware for blocking paths.
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    def connect(path : String, type : ::Socket::Type) : IO
      check_path!(path)
      super
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      check_path!(path)
      super
    end
  end
end
