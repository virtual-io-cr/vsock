require "./spec_helper"

describe VSock::TCP::Socket do
  describe "with memory provider" do
    it "creates a TCP socket with addresses" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.should be_a(VSock::TCP::Socket)
      socket.local_address.should be_a(::Socket::IPAddress)
      socket.remote_address.should be_a(::Socket::IPAddress)
      socket.remote_address.address.should eq("192.0.2.1")
      socket.remote_address.port.should eq(80)

      socket.close
      server.close
    end

    it "writes data successfully" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      data = "Hello, World!".to_slice
      socket.write(data)
      socket.flush

      socket.close
      server.close
    end

    it "reads from socket without errors" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      ready = Channel(Nil).new

      spawn do
        begin
          client = server.accept
          client.write("test".to_slice)
          client.flush
          ready.send(nil) # Signal that data is ready
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)
      Fiber.yield   # Let spawned fiber run
      ready.receive # Wait for server to write data

      buffer = Bytes.new(4)
      bytes_read = socket.read(buffer)

      bytes_read.should eq(4)
      String.new(buffer).should eq("test")

      socket.close
      server.close
    end

    it "raises when writing to closed socket" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)
      socket.close

      expect_raises(IO::Error, "Socket is closed") do
        socket.write("test".to_slice)
      end

      server.close
    end

    it "raises when reading from closed socket" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)
      socket.close

      expect_raises(IO::Error, "Socket is closed") do
        buffer = Bytes.new(10)
        socket.read(buffer)
      end

      server.close
    end

    it "tracks closed state" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.closed?.should be_false
      socket.close
      socket.closed?.should be_true

      server.close
    end

    it "can close multiple times safely" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.close
      socket.close # Should not raise
      socket.closed?.should be_true

      server.close
    end

    it "has TCP_NODELAY disabled by default on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_nodelay?.should be_false

      socket.close
      server.close
    end

    it "can set TCP_NODELAY on mock sockets without effect" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_nodelay = true
      # Mock sockets don't actually support TCP_NODELAY
      socket.tcp_nodelay?.should be_false

      socket.close
      server.close
    end

    it "returns 0 for tcp_keepalive_idle on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_idle.should eq(0)

      socket.close
      server.close
    end

    it "accepts tcp_keepalive_idle= on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_idle = 30
      # Mock sockets don't actually support keepalive
      socket.tcp_keepalive_idle.should eq(0)

      socket.close
      server.close
    end

    it "returns 0 for tcp_keepalive_interval on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_interval.should eq(0)

      socket.close
      server.close
    end

    it "accepts tcp_keepalive_interval= on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_interval = 5
      # Mock sockets don't actually support keepalive
      socket.tcp_keepalive_interval.should eq(0)

      socket.close
      server.close
    end

    it "returns 0 for tcp_keepalive_count on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_count.should eq(0)

      socket.close
      server.close
    end

    it "accepts tcp_keepalive_count= on mock sockets" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.tcp_keepalive_count = 3
      # Mock sockets don't actually support keepalive
      socket.tcp_keepalive_count.should eq(0)

      socket.close
      server.close
    end

    it "supports close_read without error" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.close_read
      # Mock sockets don't implement half-close, but method should not raise

      socket.close
      server.close
    end

    it "supports close_write without error" do
      network = VSock::TCP.memory
      server = network.server.new("192.0.2.1", 80)
      spawn do
        begin
          server.accept
        rescue IO::Error
          # Server closed - expected
        end
      end

      socket = network.socket.new("example.com", 80)

      socket.close_write
      # Mock sockets don't implement half-close, but method should not raise

      socket.close
      server.close
    end
  end
end
