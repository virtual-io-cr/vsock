module VSock::Middleware
  # Reusable DNS override core for custom hostname resolution.
  # Include this module in DelegatingProvider subclasses.
  module ResolverCore
    @dns_overrides : Hash(String, Array(::Socket::IPAddress)) = {} of String => Array(::Socket::IPAddress)

    # Map a hostname to specific IP addresses
    def map_host(hostname : String, *addresses : ::Socket::IPAddress) : self
      @dns_overrides[hostname] = addresses.to_a
      self
    end

    # Map a hostname to a specific IP address string
    def map_host(hostname : String, ip : String, port : Int32 = 0) : self
      @dns_overrides[hostname] = [::Socket::IPAddress.new(ip, port)]
      self
    end

    # Check if there's an override for this hostname
    protected def resolve_override(hostname : String) : Array(::Socket::IPAddress)?
      @dns_overrides[hostname]?
    end
  end
end
