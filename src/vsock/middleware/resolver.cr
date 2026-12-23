require "sync/rw_lock"

module VSock::Middleware
  # Reusable DNS override core for custom hostname resolution.
  # Include this module in DelegatingProvider subclasses.
  module ResolverCore
    @dns_overrides = {} of String => Array(::Socket::IPAddress)
    @resolver_lock = Sync::RWLock.new

    # Map a hostname to specific IP addresses
    def map_host(hostname : String, *addresses : ::Socket::IPAddress) : self
      key = hostname.strip.downcase.rstrip('.')
      @resolver_lock.write do
        @dns_overrides[key] = addresses.to_a
      end
      self
    end

    # Map a hostname to a specific IP address string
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
