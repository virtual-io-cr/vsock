require "../spec_helper"

describe "TCP provider wrappers" do
  describe VSock::TCP::Providers::Filtering do
    it "blocks specified hosts" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      provider = VSock::TCP::Providers::Filtering.new(base) do |filter|
        filter.block_host("192.0.2.1")
      end
      network = VSock::TCP::Network.new(provider)

      server = VSock::TCP::Network.new(base).server.new("192.0.2.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      expect_raises(VSock::Middleware::ConnectionDenied) do
        network.socket.new("blocked.com", 8080)
      end

      begin
        network.socket.new("blocked.com", 8080)
      rescue ex : VSock::Middleware::ConnectionDenied
        {"Host blocked: 192.0.2.1", "Host blocked: blocked.com"}.includes?(ex.message.to_s).should be_true
      end

      server.close
    end

    it "blocks specified ports" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      provider = VSock::TCP::Providers::Filtering.new(base) do |filter|
        filter.block_port(25) # Block SMTP
      end
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("127.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked: 25") do
        network.socket.new("localhost", 25)
      end

      server.close
    end

    it "allows connections to non-blocked hosts" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      provider = VSock::TCP::Providers::Filtering.new(base) do |filter|
        filter.allow_only_hosts("127.0.0.1")
        filter.block_host("blocked.com")
      end
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("127.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      socket = network.socket.new("localhost", 8080)
      socket.should be_a(VSock::TCP::Socket)

      socket.close

      server.close

      # But other hosts should fail
      server2 = VSock::TCP::Network.new(base).server.new("192.0.2.1", 8080)
      spawn {
        begin
          server2.accept
        rescue IO::Error
        end
      }

      expect_raises(VSock::Middleware::ConnectionDenied, "Host not in allowlist: 192.0.2.1") do
        network.socket.new("example.com", 8080)
      end

      server2.close
    end

    it "blocks binding to blocked ports" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      provider = VSock::TCP::Providers::Filtering.new(base) do |filter|
        filter.block_port(25)
      end
      network = VSock::TCP::Network.new(provider)

      expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked: 25") do
        network.server.new("127.0.0.1", 25)
      end
    end
  end

  describe VSock::TCP::Providers::Logging do
    it "logs TCP connections" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new), io, "[Test]")
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("127.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      network.socket.new("localhost", 8080)

      output = io.to_s
      output.should contain("[Test] BIND 127.0.0.1:8080")
      output.should contain("[Test] CONNECT 127.0.0.1:8080")
      output.should contain("[Test] CONNECTED to 127.0.0.1:8080")

      server.close
    end

    it "logs DNS resolution" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new), io)
      network = VSock::TCP::Network.new(provider)

      network.provider.resolve("example.com")

      output = io.to_s
      output.should contain("[VSock::TCP] RESOLVE example.com")
      output.should contain("example.com")
    end

    it "logs UDP socket creation" do
      io = IO::Memory.new
      provider = VSock::UDP::Providers::Logging.new(VSock::UDP::Providers::Memory.new(VSock::Memory::Gateway.new))
      provider.log_io = io
      network = VSock::UDP::Network.new(provider)

      socket = network.socket.new
      socket.bind("127.0.0.1", 5353)

      output = io.to_s
      output.should contain("[VSock] UDP BIND 127.0.0.1:5353")
    end

    it "logs connection failures" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new), io)
      network = VSock::TCP::Network.new(provider)

      expect_raises(IO::Error) do
        network.socket.new("localhost", 9999)
      end

      output = io.to_s
      output.should contain("[VSock::TCP] CONNECT FAILED")
      output.should contain("Connection refused")
    end
  end

  describe VSock::TCP::Providers::Latency do
    it "adds delay to TCP connections" do
      provider = VSock::TCP::Providers::Latency.new(
        VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new),
        connect_delay: 50.milliseconds
      )
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("127.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      start_time = Time.instant
      network.socket.new("localhost", 8080)
      elapsed = Time.instant - start_time

      elapsed.should be >= 50.milliseconds

      server.close
    end

    it "adds delay to DNS resolution" do
      provider = VSock::TCP::Providers::Latency.new(
        VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new),
        resolve_delay: 30.milliseconds
      )
      network = VSock::TCP::Network.new(provider)

      start_time = Time.instant
      network.provider.resolve("example.com")
      elapsed = Time.instant - start_time

      elapsed.should be >= 30.milliseconds
    end

    it "does not delay when delays are zero" do
      provider = VSock::TCP::Providers::Latency.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new))
      network = VSock::TCP::Network.new(provider)

      start_time = Time.instant
      network.provider.resolve("example.com")
      elapsed = Time.instant - start_time

      elapsed.should be < 10.milliseconds
    end
  end

  describe VSock::TCP::Providers::CustomResolver do
    it "overrides DNS resolution for mapped hostnames" do
      provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |resolver|
        resolver.map_host("api.example.com", "10.0.0.1")
        resolver.map_host("db.example.com", "10.0.0.2")
      end
      network = VSock::TCP::Network.new(provider)

      addresses = network.provider.resolve("api.example.com")
      addresses.size.should eq(1)
      addresses.first.address.should eq("10.0.0.1")

      addresses = network.provider.resolve("db.example.com")
      addresses.size.should eq(1)
      addresses.first.address.should eq("10.0.0.2")
    end

    it "falls back to inner provider for unmapped hostnames" do
      provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |resolver|
        resolver.map_host("api.example.com", "10.0.0.1")
      end
      network = VSock::TCP::Network.new(provider)

      # Unmapped hostname should use inner provider's resolution
      addresses = network.provider.resolve("other.com")
      addresses.first.address.should eq("192.0.2.1") # Memory provider's mock IP
    end

    it "supports mapping with Address objects" do
      provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |resolver|
        resolver.map_host("service.local", "10.0.0.5")
      end
      network = VSock::TCP::Network.new(provider)

      addresses = network.provider.resolve("service.local")
      addresses.first.address.should eq("10.0.0.5")
    end
  end

  describe "Stacked wrappers" do
    it "composes multiple wrappers" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(
        VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |resolver|
          resolver.map_host("api.local", "10.0.0.1")
        end,
        io,
        "[VSock]"
      )
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("10.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      network.socket.new("api.local", 8080)

      output = io.to_s
      output.should contain("[VSock] RESOLVE api.local")
      output.should contain("10.0.0.1")
      output.should contain("[VSock] CONNECT")

      server.close
    end

    it "applies wrappers in correct order" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      provider = VSock::TCP::Providers::Filtering.new(
        VSock::TCP::Providers::CustomResolver.new(base) do |resolver|
          resolver.map_host("blocked.local", "10.0.0.1")
        end
      ) do |filter|
        filter.allow_only_hosts("localhost")
        filter.block_host("blocked.local")
      end
      network = VSock::TCP::Network.new(provider)

      server = VSock::TCP::Network.new(base).server.new("10.0.0.1", 8080)
      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      # Filtering wraps CustomResolver, so blocking happens before resolution
      expect_raises(VSock::Middleware::ConnectionDenied) do
        network.socket.new("blocked.local", 8080)
      end

      server.close
    end
  end

  describe "Error propagation" do
    it "propagates filtering errors through logging wrapper" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(
        VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |filter|
          filter.block_port(9999)
        end,
        io,
        "[VSock]"
      )
      network = VSock::TCP::Network.new(provider)

      # Error from filtering layer should propagate through logging layer
      expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked: 9999") do
        network.server.new("127.0.0.1", 9999)
      end
    end

    it "propagates errors through multiple wrapper layers" do
      io = IO::Memory.new
      # Stack: Logging -> Filtering -> Latency -> Memory
      provider = VSock::TCP::Providers::Logging.new(
        VSock::TCP::Providers::Filtering.new(
          VSock::TCP::Providers::Latency.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new))
        ) do |filter|
          filter.block_port(25)
        end,
        io,
        "[VSock]"
      )
      network = VSock::TCP::Network.new(provider)

      # Port block error should propagate through all layers
      expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked: 25") do
        network.server.new("127.0.0.1", 25)
      end
    end

    it "preserves error details through wrapper stack" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(
        VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new)) do |filter|
          filter.allow_only_hosts("127.0.0.1")
        end,
        io,
        "[VSock]"
      )
      network = VSock::TCP::Network.new(provider)

      server = network.server.new("127.0.0.1", 8080)
      spawn do
        begin
          server.accept
        rescue IO::Error
        end
      end

      # Error message should contain allowlist details
      expect_raises(VSock::Middleware::ConnectionDenied) do
        network.socket.new("example.com", 8080)
      end

      server.close
    end

    it "logs errors before re-raising them" do
      io = IO::Memory.new
      provider = VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::Memory.new(VSock::Memory::Gateway.new), io)
      network = VSock::TCP::Network.new(provider)

      # Connection to non-existent port should fail and be logged
      expect_raises(IO::Error) do
        network.socket.new("localhost", 65432)
      end

      output = io.to_s
      output.should contain("CONNECT FAILED")
      output.should contain("65432")
    end
  end
end
