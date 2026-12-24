require "sync/rw_lock"

module VSock::Middleware
  # Reusable concurrency-safe DNS override core included by TCP and UDP
  # `CustomResolver` middleware providers.
  #
  # ```
  # resolver = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::Memory.new) do |r|
  #   r.map_host("api.internal", "10.0.0.1")
  # end
  # ```
  module ResolverCore
    @dns_overrides = {} of String => Array(::Socket::IPAddress)
    @resolver_lock = Sync::RWLock.new

    # Maps `hostname` (case-insensitive, trailing dot ignored) to one or more
    # `Socket::IPAddress` results. Returns `self` for chaining.
    def map_host(hostname : String, *addresses : ::Socket::IPAddress) : self
      key = hostname.strip.downcase.rstrip('.')
      @resolver_lock.write do
        @dns_overrides[key] = addresses.to_a
      end
      self
    end

    # Maps `hostname` to a single IP address string (and optional `port`).
    # Returns `self` for chaining.
    def map_host(hostname : String, ip : String, port : Int32 = 0) : self
      key = hostname.strip.downcase.rstrip('.')
      @resolver_lock.write do
        @dns_overrides[key] = [::Socket::IPAddress.new(ip, port)]
      end
      self
    end

    # Check if there's an override for this hostname
    protected def resolve_override(hostname : String) : Array(::Socket::IPAddress)?
      key = hostname.strip.downcase.rstrip('.')
      @resolver_lock.read do
        @dns_overrides[key]?
      end
    end
  end
end
