require "./spec_helper"

private class CountingTCPProvider < VSock::TCP::Providers::DelegatingProvider
  getter resolve_calls = 0

  def resolve(hostname : String) : Array(::Socket::IPAddress)
    @resolve_calls += 1
    super
  end
end

private class CountingUDPProvider < VSock::UDP::Providers::DelegatingProvider
  getter resolve_calls = 0

  def resolve(hostname : String) : Array(::Socket::IPAddress)
    @resolve_calls += 1
    super
  end
end

describe "Filtering Security Hardening" do
  describe "DNS resolution and hostname filtering" do
    it "blocks disallowed hostnames BEFORE delegating to upstream DNS (TCP)" do
      gateway = VSock::Memory::Gateway.new
      counter = CountingTCPProvider.new(VSock::TCP::Providers::Memory.new(gateway))
      provider = VSock::TCP::Providers::Filtering.new(counter) do |rules|
        rules.block_host("evil.example.com")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        provider.resolve("EVIL.EXAMPLE.COM.")
      end

      counter.resolve_calls.should eq(0)
    end

    it "blocks non-allowlisted hostnames BEFORE delegating to upstream DNS (TCP & UDP)" do
      gateway = VSock::Memory::Gateway.new
      tcp_counter = CountingTCPProvider.new(VSock::TCP::Providers::Memory.new(gateway))
      tcp_filter = VSock::TCP::Providers::Filtering.new(tcp_counter) do |rules|
        rules.allow_only_hosts("api.example.com")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) do
        tcp_filter.resolve("exfil.attacker.com")
      end
      tcp_counter.resolve_calls.should eq(0)

      udp_counter = CountingUDPProvider.new(VSock::UDP::Providers::Memory.new(gateway))
      udp_filter = VSock::UDP::Providers::Filtering.new(udp_counter) do |rules|
        rules.allow_only_hosts("api.example.com")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) do
        udp_filter.resolve("exfil.attacker.com")
      end
      udp_counter.resolve_calls.should eq(0)
    end

    it "forgets the addresses of allowlisted hostnames after a while" do
      base = VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)
      resolver = VSock::TCP::Providers::CustomResolver.new(base) do |res|
        res.map_host("api.example.com", "203.0.113.10")
      end
      filter = VSock::TCP::Providers::Filtering.new(resolver) do |rules|
        rules.allow_only_hosts("api.example.com").resolved_address_lifetime(200.milliseconds)
      end
      server = VSock::TCP::Network.new(base).server.new("203.0.113.10", 443)
      address = ::Socket::IPAddress.new("203.0.113.10", 443)

      2.times do
        expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) { filter.connect(address, nil) }
        filter.resolve("api.example.com")
        filter.connect(address, nil).close
        sleep 250.milliseconds
      end
      server.close

      expect_raises(ArgumentError) { filter.resolved_address_lifetime(0.seconds) }
    end

    it "allows allowlisted hostname to resolve and connect while blocking unapproved direct IPs" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      resolver = VSock::TCP::Providers::CustomResolver.new(base) do |res|
        res.map_host("api.example.com", "203.0.113.10")
      end
      filter = VSock::TCP::Providers::Filtering.new(resolver) do |rules|
        rules.allow_only_hosts("API.EXAMPLE.COM.")
      end

      # Start mock server on unfiltered base
      server = VSock::TCP::Network.new(base).server.new("203.0.113.10", 443)
      spawn do
        server.accept.close
      rescue IO::Error
      end

      network = VSock::TCP::Network.new(filter)
      sock = network.socket.new("api.example.com", 443)
      sock.remote_address.address.should eq("203.0.113.10")
      sock.close

      # Direct connection to an unapproved IP must still be denied
      expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) do
        filter.connect(::Socket::IPAddress.new("203.0.113.99", 443), nil)
      end

      server.close
    end

    it "prevents DNS rebinding to private networks even for allowlisted hostnames" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      resolver = VSock::TCP::Providers::CustomResolver.new(base) do |res|
        res.map_host("rebind.example.com", "169.254.169.254")
        res.map_host("rebind6.example.com", "::ffff:127.0.0.1")
      end
      filter = VSock::TCP::Providers::Filtering.new(resolver) do |rules|
        rules.allow_only_hosts("rebind.example.com", "rebind6.example.com")
        rules.block_private_networks!
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        filter.resolve("rebind.example.com")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        filter.resolve("rebind6.example.com")
      end
    end
  end

  describe "Canonical IP, IPv4-mapped IPv6, and CIDR matching" do
    it "unwraps IPv4-mapped IPv6 addresses before checking rules" do
      base = VSock::TCP::Providers::Memory.new
      filter = VSock::TCP::Providers::Filtering.new(base) do |rules|
        rules.block_host("127.0.0.0/8")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        filter.connect(::Socket::IPAddress.new("::ffff:127.0.0.1", 80), nil)
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        filter.resolve("::ffff:127.0.0.1")
      end
    end

    it "supports CIDR ranges for IPv4 and IPv6 in block_host and allow_only_hosts" do
      base = VSock::TCP::Providers::Memory.new
      filter = VSock::TCP::Providers::Filtering.new(base) do |rules|
        rules.allow_only_hosts("203.0.113.0/24", "2001:db8::/32")
        rules.block_host("203.0.113.128/25")
      end

      filter.resolve("203.0.113.5").first.address.should eq("203.0.113.5")
      filter.resolve("2001:db8::1").first.address.should eq("2001:db8::1")

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        filter.resolve("203.0.113.200")
      end

      expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) do
        filter.resolve("198.51.100.1")
      end
    end

    it "blocks all private, loopback, link-local, and metadata ranges with block_private_networks!" do
      base = VSock::TCP::Providers::Memory.new
      filter = VSock::TCP::Providers::Filtering.new(base) do |rules|
        rules.block_private_networks!
      end

      blocked_ips = [
        "127.0.0.1",
        "10.1.2.3",
        "172.16.5.4",
        "192.168.1.1",
        "169.254.169.254",
        "100.64.0.1",
        "0.0.0.0",
        "::1",
        "fc00::1",
        "fd12:3456::1",
        "fe80::1",
        "::ffff:10.0.0.1",
        "::ffff:169.254.169.254",
      ]

      blocked_ips.each do |ip|
        expect_raises(VSock::Middleware::ConnectionDenied) do
          filter.resolve(ip)
        end
      end

      # Public IP should remain allowed
      filter.resolve("8.8.8.8").first.address.should eq("8.8.8.8")
    end
  end

  describe "bind, create, multicast, and broadcast filtering" do
    it "enforces host rules on TCP::Providers::Filtering#bind" do
      base = VSock::TCP::Providers::Memory.new
      filter = VSock::TCP::Providers::Filtering.new(base) do |rules|
        rules.block_host("0.0.0.0")
      end
      network = VSock::TCP::Network.new(filter)

      expect_raises(VSock::Middleware::ConnectionDenied, /Host blocked/) do
        network.server.new("0.0.0.0", 8080)
      end
    end

    it "enforces host rules on UDP::Providers::Filtering#create" do
      base = VSock::UDP::Providers::Memory.new
      filter = VSock::UDP::Providers::Filtering.new(base) do |rules|
        rules.allow_only_hosts("127.0.0.1")
      end
      network = VSock::UDP::Network.new(filter)

      sock = network.socket.new
      expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) do
        sock.bind("0.0.0.0", 9000)
      end
      sock.close
    end

    it "sends no query for unlisted names if only addresses are allowed and such names are blocked" do
      counter = CountingUDPProvider.new(VSock::UDP::Providers::Memory.new)
      addresses = VSock::UDP::Providers::Filtering.new(counter, &.allow_only_hosts("203.0.113.0/24").block_unlisted_names!)
      names = VSock::UDP::Providers::Filtering.new(counter, &.allow_only_hosts("api.example.com").block_unlisted_names!)
      blocklist = VSock::UDP::Providers::Filtering.new(counter, &.block_private_networks!.block_unlisted_names!)
      {addresses, names, blocklist}.each do |filter|
        expect_raises(VSock::Middleware::ConnectionDenied, /Host not in allowlist/) { filter.resolve("secret.attacker.com") }
      end
      counter.resolve_calls.should eq 0

      names.resolve("API.example.com.").should_not be_empty
      counter.resolve_calls.should eq 1
    end

    it "refuses blocked destinations when a UDP socket connects" do
      filter = VSock::UDP::Providers::Filtering.new(VSock::UDP::Providers::Memory.new, &.block_port(53).block_host("10.0.0.0/8"))
      # Middleware around the filter passes the question on.
      {filter, VSock::UDP::Providers::Latency.new(filter)}.each do |provider|
        socket = VSock::UDP::Network.new(provider).socket.new
        { {"203.0.113.1", 53}, {"10.1.2.3", 80} }.each do |address, port|
          expect_raises(VSock::Middleware::ConnectionDenied) { socket.connect(::Socket::IPAddress.new(address, port)) }
          expect_raises(::Socket::Error, "Not connected") { socket.send("data") }
        end
        allowed = ::Socket::IPAddress.new("203.0.113.1", 80)
        socket.connect(allowed)
        socket.remote_address.should eq allowed
        socket.close
      end
    end

    it "gates UDP join_group and broadcast= when blocked by filtering" do
      base = VSock::UDP::Providers::Memory.new
      filter = VSock::UDP::Providers::Filtering.new(base) do |rules|
        rules.block_private_networks!
      end
      network = VSock::UDP::Network.new(filter)

      sock = network.socket.new
      expect_raises(VSock::Middleware::ConnectionDenied) do
        sock.join_group(::Socket::IPAddress.new("224.0.0.1", 5353))
      end
      expect_raises(VSock::Middleware::ConnectionDenied) do
        sock.broadcast = true
      end
      sock.close
    end
  end

  describe "Unix path filtering and DGRAM interception" do
    it "canonicalizes path traversal in block_path and allow_only_path_prefixes" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::Unix::Providers::Memory.new(gateway)
      filter = VSock::Unix::Providers::Filtering.new(base) do |rules|
        rules.allow_only_path_prefixes("/tmp/vsock_allowed")
        rules.block_path("/tmp/vsock_allowed/secret.sock")
      end
      network = VSock::Unix::Network.new(filter)

      # Allowed path under prefix works
      server = network.server.new("/tmp/vsock_allowed/app.sock")
      server.close

      # Path traversal escaping prefix is denied
      expect_raises(VSock::Middleware::ConnectionDenied, /Path not in allowlist/) do
        network.server.new("/tmp/vsock_allowed/../escaped.sock")
      end

      # Sibling prefix boundary (/tmp/vsock_allowed2) is NOT matched
      expect_raises(VSock::Middleware::ConnectionDenied, /Path not in allowlist/) do
        network.server.new("/tmp/vsock_allowed2/app.sock")
      end

      # Path traversal targeting blocked path is denied
      expect_raises(VSock::Middleware::ConnectionDenied, /Path blocked/) do
        network.server.new("/tmp/vsock_allowed/sub/../secret.sock")
      end
    end

    it "supports exact allow_only_paths" do
      base = VSock::Unix::Providers::Memory.new
      filter = VSock::Unix::Providers::Filtering.new(base) do |rules|
        rules.allow_only_paths("/tmp/only_this.sock")
      end
      network = VSock::Unix::Network.new(filter)

      server = network.server.new("/tmp/only_this.sock")
      server.close

      expect_raises(VSock::Middleware::ConnectionDenied, /Path not in allowlist/) do
        network.server.new("/tmp/other.sock")
      end
    end

    it "intercepts Unix::Socket#send through Unix::Providers::Filtering" do
      base = VSock::Unix::Providers::Memory.new
      filter = VSock::Unix::Providers::Filtering.new(base) do |rules|
        rules.block_path("/tmp/blocked_dgram.sock")
      end
      network = VSock::Unix::Network.new(filter)

      s1, s2 = network.socket.pair
      expect_raises(VSock::Middleware::ConnectionDenied, /Path blocked/) do
        s1.send("hello", to: ::Socket::UNIXAddress.new("/tmp/sub/../blocked_dgram.sock"))
      end
      s1.close
      s2.close
    end
  end
end
