require "./spec_helper"

private RULES = VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::Memory.new, &.block_private_networks!)

private def blocked?(ip : String) : Bool
  RULES.resolve(ip)
  false
rescue VSock::Middleware::ConnectionDenied
  true
end

# Every range, by its first and last address, and the addresses just before and
# just after it where those are public. `nil` stands for a neighbour that is
# itself special, or that does not exist.
private RANGES = {
  # IPv4
  {"0.0.0.0/8", nil, "0.0.0.0", "0.255.255.255", "1.0.0.0"},
  {"10.0.0.0/8", "9.255.255.255", "10.0.0.0", "10.255.255.255", "11.0.0.0"},
  {"100.64.0.0/10", "100.63.255.255", "100.64.0.0", "100.127.255.255", "100.128.0.0"},
  {"127.0.0.0/8", "126.255.255.255", "127.0.0.0", "127.255.255.255", "128.0.0.0"},
  {"169.254.0.0/16", "169.253.255.255", "169.254.0.0", "169.254.255.255", "169.255.0.0"},
  {"172.16.0.0/12", "172.15.255.255", "172.16.0.0", "172.31.255.255", "172.32.0.0"},
  {"192.0.0.0/24", "191.255.255.255", "192.0.0.0", "192.0.0.255", "192.0.1.0"},
  {"192.0.2.0/24", "192.0.1.255", "192.0.2.0", "192.0.2.255", "192.0.3.0"},
  {"192.88.99.0/24", "192.88.98.255", "192.88.99.0", "192.88.99.255", "192.88.100.0"},
  {"192.168.0.0/16", "192.167.255.255", "192.168.0.0", "192.168.255.255", "192.169.0.0"},
  {"198.18.0.0/15", "198.17.255.255", "198.18.0.0", "198.19.255.255", "198.20.0.0"},
  {"198.51.100.0/24", "198.51.99.255", "198.51.100.0", "198.51.100.255", "198.51.101.0"},
  {"203.0.113.0/24", "203.0.112.255", "203.0.113.0", "203.0.113.255", "203.0.114.0"},
  {"224.0.0.0/4", "223.255.255.255", "224.0.0.0", "239.255.255.255", nil},
  {"240.0.0.0/4", nil, "240.0.0.0", "255.255.255.255", nil},
  # IPv6
  {"::/128", nil, "::", "::", nil},
  {"::1/128", nil, "::1", "::1", nil},
  {"::/96", nil, "::", "::ffff:ffff", "::1:0:0"},
  {"::ffff:0:0:0/96", "::fffe:ffff:ffff:ffff", "::ffff:0:0:0", "::ffff:0:ffff:ffff", "::ffff:1:0:0"},
  {"64:ff9b::/96", "64:ff9a:ffff:ffff:ffff:ffff:ffff:ffff", "64:ff9b::", "64:ff9b::ffff:ffff", "64:ff9b::1:0:0"},
  {"64:ff9b:1::/48", "64:ff9b:0:ffff:ffff:ffff:ffff:ffff", "64:ff9b:1::", "64:ff9b:1:ffff:ffff:ffff:ffff:ffff", "64:ff9b:2::"},
  {"100::/64", "ff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "100::", "100::ffff:ffff:ffff:ffff", nil},
  {"100:0:0:1::/64", nil, "100:0:0:1::", "100::1:ffff:ffff:ffff:ffff", "100:0:0:2::"},
  {"2001::/23", "2000:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "2001::", "2001:1ff:ffff:ffff:ffff:ffff:ffff:ffff", "2001:200::"},
  {"2001:db8::/32", "2001:db7:ffff:ffff:ffff:ffff:ffff:ffff", "2001:db8::", "2001:db8:ffff:ffff:ffff:ffff:ffff:ffff", "2001:db9::"},
  {"2002::/16", "2001:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "2002::", "2002:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "2003::"},
  {"3fff::/20", "3ffe:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "3fff::", "3fff:fff:ffff:ffff:ffff:ffff:ffff:ffff", "3fff:1000::"},
  {"5f00::/16", "5eff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "5f00::", "5f00:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "5f01::"},
  {"fc00::/7", "fbff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "fc00::", "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "fe00::"},
  {"fe80::/10", "fe7f:ffff:ffff:ffff:ffff:ffff:ffff:ffff", "fe80::", "febf:ffff:ffff:ffff:ffff:ffff:ffff:ffff", nil},
  {"fec0::/10", nil, "fec0::", "feff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", nil},
  {"ff00::/8", nil, "ff00::", "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff", nil},
}

describe "FilteringRules#block_private_networks!" do
  RANGES.each do |range, before, first, last, after|
    it "blocks #{range}, and nothing next to it" do
      blocked?(first).should be_true
      blocked?(last).should be_true
      blocked?(before).should be_false if before
      blocked?(after).should be_false if after
    end
  end

  it "tests the boundaries of every range in the list" do
    VSock::Middleware::FilteringRules::PRIVATE_NETWORK_CIDRS.sort.should eq(RANGES.map(&.[0]).to_a.sort)
  end

  it "judges an IPv4-mapped address by the IPv4 address in it" do
    blocked?("::ffff:192.0.2.1").should be_true
    blocked?("::ffff:c612:1").should be_true # 198.18.0.1
    blocked?("::ffff:8.8.8.8").should be_false
  end

  it "blocks addresses which carry a private IPv4 address to a gateway" do
    blocked?("::10.0.0.1").should be_true               # IPv4-compatible
    blocked?("::ffff:0:10.0.0.1").should be_true        # IPv4-translated
    blocked?("64:ff9b::169.254.169.254").should be_true # NAT64
    blocked?("2002:7f00:1::1").should be_true           # 6to4, 127.0.0.1
    blocked?("2001:0:7f00:1::f5ff:fffe").should be_true # Teredo
  end

  it "blocks the ranges for UDP as well" do
    base = VSock::UDP::Providers::Memory.new
    filter = VSock::UDP::Providers::Filtering.new(base, &.block_private_networks!)
    expect_raises(VSock::Middleware::ConnectionDenied) { filter.resolve("64:ff9b::a00:1") }
    filter.resolve("8.8.8.8").first.address.should eq("8.8.8.8")
  end
end
