require "./spec_helper"

describe ::Socket::IPAddress do
  describe "#initialize" do
    it "creates an IPv4 address" do
      addr = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr.address.should eq("127.0.0.1")
      addr.port.should eq(8080)
      addr.family.should eq(::Socket::Family::INET)
    end

    it "creates an IPv6 address" do
      addr = ::Socket::IPAddress.new("::1", 8080)
      addr.address.should eq("::1")
      addr.port.should eq(8080)
      addr.family.should eq(::Socket::Family::INET6)
    end
  end

  describe "#to_s" do
    it "formats IPv4 address as host:port" do
      addr = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr.to_s.should eq("127.0.0.1:8080")
    end

    it "formats IPv6 address with brackets" do
      addr = ::Socket::IPAddress.new("::1", 8080)
      addr.to_s.should eq("[::1]:8080")
    end
  end

  describe "#==" do
    it "returns true for identical addresses" do
      addr1 = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr2 = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr1.should eq(addr2)
    end

    it "returns false for different hosts" do
      addr1 = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr2 = ::Socket::IPAddress.new("192.168.1.1", 8080)
      addr1.should_not eq(addr2)
    end

    it "returns false for different ports" do
      addr1 = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr2 = ::Socket::IPAddress.new("127.0.0.1", 9090)
      addr1.should_not eq(addr2)
    end

    it "returns false for different families" do
      addr1 = ::Socket::IPAddress.new("127.0.0.1", 8080)
      addr2 = ::Socket::IPAddress.new("::1", 8080)
      addr1.should_not eq(addr2)
    end
  end
end
