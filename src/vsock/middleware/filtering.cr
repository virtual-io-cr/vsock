require "sync/rw_lock"

module VSock::Middleware
  # Canonical representation of an IPv4 or IPv6 address.
  # IPv4-mapped IPv6 addresses (::ffff:0:0/96) are automatically unwrapped to IPv4
  # so filtering rules cannot be bypassed using mapped notation.
  struct CanonicalIP
    getter bytes : StaticArray(UInt8, 16)
    getter? v4 : Bool

    def initialize(@bytes : StaticArray(UInt8, 16), @v4 : Bool)
    end

    def_equals_and_hash @bytes, @v4

    def self.from_v4(fields : UInt8[4]) : CanonicalIP
      bytes = StaticArray(UInt8, 16).new(0_u8)
      bytes[0] = fields[0]
      bytes[1] = fields[1]
      bytes[2] = fields[2]
      bytes[3] = fields[3]
      CanonicalIP.new(bytes, true)
    end

    def self.ipv4_mapped_v6?(v6 : UInt16[8]) : Bool
      (0..4).all? { |i| v6[i] == 0_u16 } && v6[5] == 0xffff_u16
    end

    def self.strip_brackets(host : String) : String
      clean = host.strip
      clean.starts_with?('[') && clean.ends_with?(']') ? clean[1...-1] : clean
    end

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

  # CIDR prefix matcher for IPv4 and IPv6 addresses.
  struct CIDR
    getter network : CanonicalIP
    getter prefix_len : Int32

    def initialize(@network : CanonicalIP, @prefix_len : Int32)
    end

    def self.parse?(spec : String) : CIDR?
      clean = spec.strip
      if slash_idx = clean.index('/')
        parse_with_prefix?(clean[0...slash_idx], clean[(slash_idx + 1)..])
      else
        ip = CanonicalIP.parse?(clean)
        return nil unless ip
        CIDR.new(ip, ip.v4? ? 32 : 128)
      end
    end

    private def self.parse_with_prefix?(ip_part : String, prefix_part : String) : CIDR?
      prefix = prefix_part.to_i?
      return nil unless prefix && prefix >= 0

      ip = CanonicalIP.parse?(ip_part)
      return nil unless ip

      if ipv4_mapped_literal?(ip_part)
        return nil if prefix > 128
        adjusted = prefix >= 96 ? prefix - 96 : 0
        return CIDR.new(ip, adjusted)
      end

      max_prefix = ip.v4? ? 32 : 128
      return nil if prefix > max_prefix
      CIDR.new(ip, prefix)
    end

    private def self.ipv4_mapped_literal?(ip_part : String) : Bool
      stripped = CanonicalIP.strip_brackets(ip_part)
      v6 = ::Socket::IPAddress.parse_v6_fields?(stripped)
      v6 ? CanonicalIP.ipv4_mapped_v6?(v6) : false
    end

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

  # Thread-safe filtering rules for host/IP/CIDR/port/path blocking and allowlisting.
  # Uses Sync::RWLock (shared read lock on hot-path checks, exclusive write lock on mutation).
  module FilteringRules
    PRIVATE_NETWORK_CIDRS = [
      # IPv4 private, loopback, link-local, CGNAT, unspecified, multicast, reserved
      "0.0.0.0/8",
      "10.0.0.0/8",
      "100.64.0.0/10",
      "127.0.0.0/8",
      "169.254.0.0/16",
      "172.16.0.0/12",
      "192.168.0.0/16",
      "224.0.0.0/4",
      "240.0.0.0/4",
      # IPv6 unspecified, loopback, unique local, link-local, multicast
      "::/128",
      "::1/128",
      "fc00::/7",
      "fe80::/10",
      "ff00::/8",
    ]

    @rules_lock = Sync::RWLock.new
    @blocked_hostnames = Set(String).new
    @blocked_cidrs = [] of CIDR
    @blocked_ports = Set(Int32).new
    @blocked_paths = Set(String).new
    @allowlist_active = false
    @allowed_hostnames = Set(String).new
    @allowed_cidrs = [] of CIDR
    @resolved_allowed_ips = Set(CanonicalIP).new
    @allowed_paths : Set(String)? = nil
    @allowed_path_prefixes : Array(String)? = nil

    # Block connections to a specific hostname, IP address, or CIDR range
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

    # Block all private, loopback, link-local, CGNAT, multicast, and reserved networks
    # (both IPv4 and IPv6, including IPv4-mapped IPv6).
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

    # Block connections to a specific port
    def block_port(port : Int32) : self
      @rules_lock.write do
        @blocked_ports << port
      end
      self
    end

    # Block connections to a specific path (for Unix sockets)
    def block_path(path : String) : self
      canon = canonicalize_path(path)
      @rules_lock.write do
        @blocked_paths << canon
      end
      self
    end

    # Only allow connections to specified hostnames, IP addresses, or CIDR ranges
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

    # Only allow connections to exact Unix socket paths
    def allow_only_paths(*paths : String) : self
      canon_set = Set(String).new
      paths.each { |path| canon_set << canonicalize_path(path) }
      @rules_lock.write do
        @allowed_paths = canon_set
      end
      self
    end

    # Only allow Unix socket paths under one of the specified directory prefixes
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

          if @allowlist_active && !@allowed_hostnames.empty?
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
        raise last_denied || ConnectionDenied.new("Host blocked: #{hostname}")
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
        unless @allowed_cidrs.any?(&.matches?(ip)) || @resolved_allowed_ips.includes?(ip)
          return ConnectionDenied.new("Host not in allowlist: #{addr_str}")
        end
      end

      nil
    end

    private def cache_resolved_ips(ips : Array(CanonicalIP)) : Nil
      return if ips.empty?
      @rules_lock.write do
        ips.each { |ip| @resolved_allowed_ips << ip }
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

          if @allowlist_active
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
        unless @allowed_cidrs.any?(&.matches?(ip)) || @resolved_allowed_ips.includes?(ip)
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

  # Exception raised when a connection is denied by filtering rules
  class ConnectionDenied < Exception
  end
end
