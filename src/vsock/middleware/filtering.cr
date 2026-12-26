require "sync/rw_lock"

# Shared middleware building blocks (filtering, latency, logging, and custom DNS
# resolution) mixed into protocol-specific TCP, UDP, and Unix provider wrappers.
module VSock::Middleware
  # Canonical representation of an IPv4 or IPv6 address.
  #
  # IPv4-mapped IPv6 addresses (`::ffff:0:0/96`), bracketed literals
  # (`[::1]`), and IPv6 zone IDs (`fe80::1%en0`) are normalized automatically
  # so filtering rules cannot be bypassed via alternative IP notations.
  #
  # ```
  # a = VSock::Middleware::CanonicalIP.parse?("127.0.0.1")
  # b = VSock::Middleware::CanonicalIP.parse?("::ffff:127.0.0.1")
  # a == b # => true
  # ```
  struct CanonicalIP
    # Raw address bytes (first 4 bytes used when `#v4?` is `true`, all 16 when IPv6).
    getter bytes : StaticArray(UInt8, 16)

    # Returns `true` if this canonical address is IPv4 (including unwrapped `::ffff:0:0/96`).
    getter? v4 : Bool

    # Creates a `CanonicalIP` from raw bytes and address-family flag.
    def initialize(@bytes : StaticArray(UInt8, 16), @v4 : Bool)
    end

    def_equals_and_hash @bytes, @v4

    # :nodoc:
    def self.from_v4(fields : UInt8[4]) : CanonicalIP
      bytes = StaticArray(UInt8, 16).new(0_u8)
      bytes[0] = fields[0]
      bytes[1] = fields[1]
      bytes[2] = fields[2]
      bytes[3] = fields[3]
      CanonicalIP.new(bytes, true)
    end

    # :nodoc:
    def self.ipv4_mapped_v6?(v6 : UInt16[8]) : Bool
      (0..4).all? { |i| v6[i] == 0_u16 } && v6[5] == 0xffff_u16
    end

    # :nodoc:
    def self.strip_brackets(host : String) : String
      clean = host.strip
      clean.starts_with?('[') && clean.ends_with?(']') ? clean[1...-1] : clean
    end

    # Parses an IPv4 or IPv6 literal string into a `CanonicalIP`, or returns `nil`
    # if `host` is not a valid IP literal (e.g. a DNS hostname).
    #
    # ```
    # VSock::Middleware::CanonicalIP.parse?("[::1]").not_nil!.v4? # => false
    # VSock::Middleware::CanonicalIP.parse?("example.com")        # => nil
    # ```
    def self.parse?(host : String) : CanonicalIP?
      clean = strip_brackets(host)
      if zone_idx = clean.index('%')
        clean = clean[0...zone_idx]
      end

      if v4 = ::Socket::IPAddress.parse_v4_fields?(clean)
        return from_v4(v4)
      end

      if v6 = ::Socket::IPAddress.parse_v6_fields?(clean)
        return from_v6(v6)
      end

      nil
    end

    private def self.from_v6(v6 : UInt16[8]) : CanonicalIP
      # Unwrap IPv4-mapped IPv6 (::ffff:a.b.c.d -> a.b.c.d)
      if ipv4_mapped_v6?(v6)
        v4_fields = StaticArray(UInt8, 4).new(0_u8)
        v4_fields[0] = (v6[6] >> 8).to_u8
        v4_fields[1] = (v6[6] & 0xff_u16).to_u8
        v4_fields[2] = (v6[7] >> 8).to_u8
        v4_fields[3] = (v6[7] & 0xff_u16).to_u8
        return from_v4(v4_fields)
      end

      bytes = StaticArray(UInt8, 16).new(0_u8)
      8.times do |i|
        bytes[i * 2] = (v6[i] >> 8).to_u8
        bytes[i * 2 + 1] = (v6[i] & 0xff_u16).to_u8
      end
      CanonicalIP.new(bytes, false)
    end
  end

  # CIDR prefix matcher for IPv4 and IPv6 addresses (including IPv4-mapped IPv6).
  #
  # ```
  # cidr = VSock::Middleware::CIDR.parse?("10.0.0.0/8").not_nil!
  # cidr.matches?(VSock::Middleware::CanonicalIP.parse?("10.1.2.3").not_nil!)        # => true
  # cidr.matches?(VSock::Middleware::CanonicalIP.parse?("::ffff:10.1.2.3").not_nil!) # => true
  # cidr.matches?(VSock::Middleware::CanonicalIP.parse?("192.168.1.1").not_nil!)     # => false
  # ```
  struct CIDR
    # Canonical network address.
    getter network : CanonicalIP

    # Prefix length in bits (`0..32` for IPv4, `0..128` for IPv6).
    getter prefix_len : Int32

    # Creates a `CIDR` from a canonical `network` and `prefix_len`.
    def initialize(@network : CanonicalIP, @prefix_len : Int32)
    end

    # Parses a CIDR range (e.g. `"10.0.0.0/8"`, `"fc00::/7"`) or bare IP
    # address (treated as `/32` or `/128`). Returns `nil` if `spec` is invalid.
    def self.parse?(spec : String) : CIDR?
      clean = spec.strip
      if slash_idx = clean.index('/')
        parse_with_prefix?(clean[0...slash_idx], clean[(slash_idx + 1)..])
      else
        ip = CanonicalIP.parse?(clean)
        return unless ip
        CIDR.new(ip, ip.v4? ? 32 : 128)
      end
    end

    private def self.parse_with_prefix?(ip_part : String, prefix_part : String) : CIDR?
      prefix = prefix_part.to_i?
      return unless prefix && prefix >= 0

      ip = CanonicalIP.parse?(ip_part)
      return unless ip

      if ipv4_mapped_literal?(ip_part)
        return if prefix > 128
        adjusted = prefix >= 96 ? prefix - 96 : 0
        return CIDR.new(ip, adjusted)
      end

      max_prefix = ip.v4? ? 32 : 128
      return if prefix > max_prefix
      CIDR.new(ip, prefix)
    end

    private def self.ipv4_mapped_literal?(ip_part : String) : Bool
      stripped = CanonicalIP.strip_brackets(ip_part)
      v6 = ::Socket::IPAddress.parse_v6_fields?(stripped)
      v6 ? CanonicalIP.ipv4_mapped_v6?(v6) : false
    end

    # Returns `true` if `ip` falls within this CIDR prefix.
    def matches?(ip : CanonicalIP) : Bool
      return false unless @network.v4? == ip.v4?

      full_bytes = @prefix_len // 8
      rem_bits = @prefix_len % 8

      full_bytes.times do |i|
        return false if @network.bytes[i] != ip.bytes[i]
      end

      if rem_bits > 0
        mask = (0xff_u8 << (8 - rem_bits))
        return false if (@network.bytes[full_bytes] & mask) != (ip.bytes[full_bytes] & mask)
      end

      true
    end
  end

  # Concurrency-safe filtering rules for host/IP/CIDR/port/path blocking and allowlisting.
  #
  # Included by `VSock::TCP::Providers::Filtering`, `VSock::UDP::Providers::Filtering`,
  # and `VSock::Unix::Providers::Filtering`. Uses `Sync::RWLock` (shared read lock
  # on hot-path checks, exclusive write lock on rule updates).
  #
  # ```
  # filter = VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::Memory.new) do |f|
  #   f.block_private_networks!
  #   f.block_port(25)
  #   f.allow_only_hosts("api.example.com", "203.0.113.0/24")
  # end
  # ```
  module FilteringRules
    # Built-in CIDR blocks enforced by `#block_private_networks!`: everything in
    # the IANA IPv4 and IPv6 special-purpose address registries that is not meant
    # for hosts on the public internet, and multicast.
    #
    # IPv6 ranges which embed IPv4 addresses (IPv4-compatible, IPv4-translated,
    # NAT64, 6to4, Teredo) are blocked as a whole, since a gateway would forward to
    # the embedded address. IPv4-mapped addresses (`::ffff:0:0/96`) are not listed,
    # as they are always judged by the IPv4 address in them.
    PRIVATE_NETWORK_CIDRS = [
      # IPv4
      "0.0.0.0/8",       # this network, unspecified
      "10.0.0.0/8",      # private use
      "100.64.0.0/10",   # shared address space (CGNAT)
      "127.0.0.0/8",     # loopback
      "169.254.0.0/16",  # link-local, cloud metadata services
      "172.16.0.0/12",   # private use
      "192.0.0.0/24",    # IETF protocol assignments
      "192.0.2.0/24",    # documentation (TEST-NET-1)
      "192.88.99.0/24",  # 6to4 relay anycast (deprecated)
      "192.168.0.0/16",  # private use
      "198.18.0.0/15",   # benchmarking
      "198.51.100.0/24", # documentation (TEST-NET-2)
      "203.0.113.0/24",  # documentation (TEST-NET-3)
      "224.0.0.0/4",     # multicast
      "240.0.0.0/4",     # reserved, limited broadcast
      # IPv6
      "::/128",          # unspecified
      "::1/128",         # loopback
      "::/96",           # IPv4-compatible (deprecated)
      "::ffff:0:0:0/96", # IPv4-translated
      "64:ff9b::/96",    # NAT64 well-known prefix
      "64:ff9b:1::/48",  # NAT64 local use
      "100::/64",        # discard only
      "100:0:0:1::/64",  # dummy prefix
      "2001::/23",       # IETF protocol assignments: Teredo, benchmarking, ORCHID
      "2001:db8::/32",   # documentation
      "2002::/16",       # 6to4
      "3fff::/20",       # documentation
      "5f00::/16",       # segment routing SIDs
      "fc00::/7",        # unique local
      "fe80::/10",       # link-local
      "fec0::/10",       # site-local (deprecated)
      "ff00::/8",        # multicast
    ]

    @rules_lock = Sync::RWLock.new
    @blocked_hostnames = Set(String).new
    @blocked_cidrs = [] of CIDR
    @blocked_ports = Set(Int32).new
    @blocked_paths = Set(String).new
    @allowlist_active = false
    @unlisted_names_blocked = false
    @allowed_hostnames = Set(String).new
    @allowed_cidrs = [] of CIDR
    # Until when addresses of allowed names may be used.
    @resolved_allowed_ips = {} of CanonicalIP => Time::Instant
    @resolved_address_lifetime : Time::Span = 1.hour
    @allowed_paths : Set(String)? = nil
    @allowed_path_prefixes : Array(String)? = nil

    # Blocks connections to a specific hostname, IP address, or CIDR range.
    # Returns `self` for chaining.
    #
    # ```
    # filter.block_host("malicious.com").block_host("10.0.0.0/8")
    # ```
    def block_host(host : String) : self
      @rules_lock.write do
        if cidr = CIDR.parse?(host)
          @blocked_cidrs << cidr
        else
          @blocked_hostnames << normalize_hostname(host)
        end
      end
      self
    end

    # Blocks all private, loopback, link-local, CGNAT, multicast, documentation,
    # and otherwise reserved IPv4 and IPv6 networks (`PRIVATE_NETWORK_CIDRS`,
    # including IPv4-mapped IPv6). Returns `self` for chaining.
    #
    # NOTE: This includes NAT64, so on an IPv6-only network with DNS64 it leaves
    # only hosts with IPv6 addresses of their own.
    def block_private_networks! : self
      @rules_lock.write do
        PRIVATE_NETWORK_CIDRS.each do |spec|
          if cidr = CIDR.parse?(spec)
            @blocked_cidrs << cidr
          end
        end
      end
      self
    end

    # Blocks connections or binds targeting `port`. Returns `self` for chaining.
    def block_port(port : Int32) : self
      @rules_lock.write do
        @blocked_ports << port
      end
      self
    end

    # Blocks Unix socket operations targeting `path` (canonicalized with symlink
    # resolution). Returns `self` for chaining.
    def block_path(path : String) : self
      canon = canonicalize_path(path)
      @rules_lock.write do
        @blocked_paths << canon
      end
      self
    end

    # Enables allowlist mode so only connections to the specified hostnames, IP
    # addresses, or CIDR ranges are permitted (block rules still take precedence).
    # Returns `self` for chaining.
    #
    # ```
    # filter.allow_only_hosts("api.example.com", "203.0.113.0/24")
    # ```
    def allow_only_hosts(*hosts : String) : self
      @rules_lock.write do
        @allowlist_active = true
        @allowed_hostnames.clear
        @allowed_cidrs.clear
        @resolved_allowed_ips.clear
        hosts.each do |host|
          if cidr = CIDR.parse?(host)
            @allowed_cidrs << cidr
          else
            @allowed_hostnames << normalize_hostname(host)
          end
        end
      end
      self
    end

    # Sets how long the addresses of a name from `#allow_only_hosts` may be used after
    # it was looked up, an hour unless changed. Returns `self` for chaining.
    #
    # Later, connections and datagrams to such an address are denied until the name is
    # looked up again, since the address may belong to somebody else by then. What is
    # connected already stays so.
    #
    # ```
    # filter.allow_only_hosts("api.example.com").resolved_address_lifetime(5.minutes)
    # ```
    def resolved_address_lifetime(lifetime : Time::Span) : self
      raise ArgumentError.new("The lifetime must be positive") unless lifetime.positive?
      @rules_lock.write { @resolved_address_lifetime = lifetime }
      self
    end

    # Refuses to look up or use any host name that was not passed to
    # `#allow_only_hosts`. Returns `self` for chaining.
    #
    # Without this, rules that only contain addresses do not apply to names until
    # they are resolved. The query itself then still reaches name servers, and can
    # carry data to whoever runs the one for its domain.
    #
    # ```
    # filter.allow_only_hosts("203.0.113.0/24").block_unlisted_names!
    # ```
    def block_unlisted_names! : self
      @rules_lock.write { @unlisted_names_blocked = true }
      self
    end

    # Enables Unix socket exact-path allowlisting (paths are canonicalized).
    # Returns `self` for chaining.
    #
    # ```
    # filter.allow_only_paths("/tmp/app.sock")
    # ```
    def allow_only_paths(*paths : String) : self
      canon_set = Set(String).new
      paths.each { |path| canon_set << canonicalize_path(path) }
      @rules_lock.write do
        @allowed_paths = canon_set
      end
      self
    end

    # Enables Unix socket directory-prefix allowlisting (prefixes are
    # canonicalized with symlink resolution). Returns `self` for chaining.
    #
    # ```
    # filter.allow_only_path_prefixes("/tmp/sandbox-sockets")
    # ```
    def allow_only_path_prefixes(*prefixes : String) : self
      canon_prefixes = prefixes.map do |prefix|
        canon = canonicalize_path(prefix)
        canon.size > 1 ? canon.rstrip('/') : canon
      end
      @rules_lock.write do
        @allowed_path_prefixes = canon_prefixes.to_a
      end
      self
    end

    # Check hostname BEFORE delegating to upstream DNS (prevents DNS tunneling/exfiltration).
    protected def check_resolve_hostname!(hostname : String) : Nil
      norm = normalize_hostname(hostname)
      @rules_lock.read do
        if ip = CanonicalIP.parse?(norm)
          check_ip_unlocked!(ip, hostname)
        else
          if @blocked_hostnames.includes?(norm)
            raise ConnectionDenied.new("Host blocked: #{hostname}")
          end

          if @unlisted_names_blocked || (@allowlist_active && !@allowed_hostnames.empty?)
            unless @allowed_hostnames.includes?(norm)
              raise ConnectionDenied.new("Host not in allowlist: #{hostname}")
            end
          end
        end
      end
    end

    # Filter resolved IP addresses against IP/CIDR rules after upstream DNS returns.
    # Caches non-blocked IPs of explicitly allowlisted hostnames so subsequent connect/send succeeds.
    protected def filter_resolved_addresses!(
      hostname : String,
      addresses : Array(::Socket::IPAddress),
    ) : Array(::Socket::IPAddress)
      return addresses if addresses.empty?

      norm = normalize_hostname(hostname)
      allowed = [] of ::Socket::IPAddress
      ips_to_cache = [] of CanonicalIP
      last_denied : ConnectionDenied? = nil
      hostname_explicitly_allowed = false

      @rules_lock.read do
        hostname_explicitly_allowed = @allowlist_active && @allowed_hostnames.includes?(norm)

        addresses.each do |addr|
          ip = CanonicalIP.parse?(addr.address)
          if ip && (denied = check_resolved_ip_unlocked(ip, addr.address, hostname_explicitly_allowed))
            last_denied = denied
            next
          end

          allowed << addr
          ips_to_cache << ip if ip && hostname_explicitly_allowed
        end
      end

      if allowed.empty?
        raise(last_denied || ConnectionDenied.new("Host blocked: #{hostname}"))
      end

      cache_resolved_ips(ips_to_cache) if hostname_explicitly_allowed
      allowed
    end

    private def check_resolved_ip_unlocked(
      ip : CanonicalIP,
      addr_str : String,
      hostname_explicitly_allowed : Bool,
    ) : ConnectionDenied?
      if @blocked_cidrs.any?(&.matches?(ip))
        return ConnectionDenied.new("Host blocked: #{addr_str}")
      end

      if @allowlist_active && !hostname_explicitly_allowed
        unless @allowed_cidrs.any?(&.matches?(ip)) || recently_resolved?(ip)
          return ConnectionDenied.new("Host not in allowlist: #{addr_str}")
        end
      end

      nil
    end

    private def recently_resolved?(ip : CanonicalIP) : Bool
      expiry = @resolved_allowed_ips[ip]?
      !expiry.nil? && Time.instant < expiry
    end

    private def cache_resolved_ips(ips : Array(CanonicalIP)) : Nil
      return if ips.empty?
      @rules_lock.write do
        now = Time.instant
        @resolved_allowed_ips.reject! { |_, expiry| expiry <= now }
        ips.each { |ip| @resolved_allowed_ips[ip] = now + @resolved_address_lifetime }
      end
    end

    # Check if host (IP or hostname) is allowed, raises ConnectionDenied if blocked
    protected def check_host!(host : String) : Nil
      norm = normalize_hostname(host)
      @rules_lock.read do
        if ip = CanonicalIP.parse?(norm)
          check_ip_unlocked!(ip, host)
        else
          if @blocked_hostnames.includes?(norm)
            raise ConnectionDenied.new("Host blocked: #{host}")
          end

          if @allowlist_active || @unlisted_names_blocked
            unless @allowed_hostnames.includes?(norm)
              raise ConnectionDenied.new("Host not in allowlist: #{host}")
            end
          end
        end
      end
    end

    # Check if port is allowed, raises ConnectionDenied if blocked
    protected def check_port!(port : Int32) : Nil
      @rules_lock.read do
        if @blocked_ports.includes?(port)
          raise ConnectionDenied.new("Port blocked: #{port}")
        end
      end
    end

    # Check if Unix socket path is allowed, raises ConnectionDenied if blocked
    protected def check_path!(path : String) : Nil
      canon = canonicalize_path(path)
      @rules_lock.read do
        if @blocked_paths.includes?(canon)
          raise ConnectionDenied.new("Path blocked: #{path}")
        end

        allowed_paths = @allowed_paths
        allowed_prefixes = @allowed_path_prefixes

        if allowed_paths || allowed_prefixes
          permitted = false
          if allowed_paths && allowed_paths.includes?(canon)
            permitted = true
          end
          if !permitted && allowed_prefixes
            permitted = allowed_prefixes.any? do |prefix|
              canon == prefix || canon.starts_with?(prefix == "/" ? "/" : "#{prefix}/")
            end
          end
          unless permitted
            raise ConnectionDenied.new("Path not in allowlist: #{path}")
          end
        end
      end
    end

    private def check_ip_unlocked!(ip : CanonicalIP, original : String) : Nil
      if @blocked_cidrs.any?(&.matches?(ip))
        raise ConnectionDenied.new("Host blocked: #{original}")
      end

      if @allowlist_active
        unless @allowed_cidrs.any?(&.matches?(ip)) || recently_resolved?(ip)
          raise ConnectionDenied.new("Host not in allowlist: #{original}")
        end
      end
    end

    private def normalize_hostname(host : String) : String
      host.strip.downcase.rstrip('.')
    end

    private def canonicalize_path(path : String) : String
      return path if path.empty?
      expanded = Path[path].expand.normalize.to_s
      if File.exists?(expanded) || File.symlink?(expanded)
        begin
          return File.realpath(expanded)
        rescue File::Error
          return expanded
        end
      end

      # Walk up to the nearest existing ancestor so symlinked prefixes
      # (e.g. /tmp -> /private/tmp on macOS) canonicalize consistently.
      tail = [] of String
      current = expanded
      loop do
        parent = File.dirname(current)
        break if parent == current
        tail << File.basename(current)
        current = parent
        if File.exists?(current) || File.symlink?(current)
          begin
            resolved = File.realpath(current)
            tail.reverse_each { |part| resolved = File.join(resolved, part) }
            return resolved
          rescue File::Error
            return expanded
          end
        end
      end

      expanded
    end
  end

  # Raised when a resolve, connect, bind, send, or Unix path operation is
  # rejected by `FilteringRules`.
  class ConnectionDenied < Exception
  end
end
