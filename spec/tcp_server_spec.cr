require "./spec_helper"

describe VSock::TCP::Server do
  describe "with memory provider" do
    it "creates a TCP server with local address" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      server.should be_a(VSock::TCP::Server)
      server.local_address.address.should eq("0.0.0.0")
      server.local_address.port.should eq(8080)

      server.close
    end

    it "accepts incoming connections" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      # Spawn client connection
      spawn do
        network.socket.new("127.0.0.1", 8080)
      end

      client = server.accept
      client.should be_a(VSock::TCP::Socket)
      client.local_address.should eq(server.local_address)
      client.remote_address.should be_a(::Socket::IPAddress)
      # NOTE: memory TCP accepts don't currently track peer IP

      client.close
      server.close
    end

    it "accepts multiple connections" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      # Spawn multiple client connections
      spawn do
        3.times do
          network.socket.new("127.0.0.1", 8080)
        end
      end

      client1 = server.accept
      client2 = server.accept
      client3 = server.accept

      client1.should be_a(VSock::TCP::Socket)
      client2.should be_a(VSock::TCP::Socket)
      client3.should be_a(VSock::TCP::Socket)

      client1.close
      client2.close
      client3.close
      server.close
    end

    it "accepts connections with block and auto-closes" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      # Spawn client connection
      spawn do
        network.socket.new("127.0.0.1", 8080)
      end

      server.accept do |client|
        client.should be_a(VSock::TCP::Socket)
        client.local_address.should eq(server.local_address)
      end

      server.close
    end

    it "can be closed" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      server.closed?.should be_false
      server.close
      server.closed?.should be_true
    end

    it "can be closed multiple times safely" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      server.close
      server.close # Should not raise
      server.closed?.should be_true
    end

    it "exchanges data with clients" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)
      response_channel = Channel(String).new

      spawn do
        client_sock = network.socket.new("127.0.0.1", 8080)
        client_sock.write("Hello".to_slice)
        buffer = Bytes.new(5)
        client_sock.read(buffer)
        response_channel.send(String.new(buffer))
        client_sock.close
      end

      server.accept do |client|
        buffer = Bytes.new(5)
        client.read(buffer)
        String.new(buffer).should eq("Hello")
        client.write("World".to_slice)
      end

      response_channel.receive.should eq("World")
      server.close
    end

    it "handles client disconnection" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      spawn do
        client_sock = network.socket.new("127.0.0.1", 8080)
        client_sock.close
      end

      server.accept do |client|
        client.should be_a(VSock::TCP::Socket)
        # Client already closed, reading should return 0 (EOF)
        buffer = Bytes.new(10)
        client.read(buffer).should eq(0)
      end

      server.close
    end

    it "provides remote address from accepted socket" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      spawn do
        network.socket.new("127.0.0.1", 8080)
      end

      client = server.accept
      client.remote_address.should be_a(::Socket::IPAddress)
      remote = client.remote_address
      remote.should_not be_nil
      remote.address.should eq("127.0.0.1")
      remote.port.should be >= 49152

      client.close
      server.close
    end

    it "accept? returns nil when no connection pending" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      server.accept?.should be_nil

      server.close
    end

    it "accept? returns socket when connection pending" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      client_sock = network.socket.new("127.0.0.1", 8080)
      accepted = server.accept?
      accepted.should_not be_nil
      accepted.should be_a(VSock::TCP::Socket)

      accepted.try(&.close)
      client_sock.close
      server.close
    end

    it "accept?(&block) yields socket when connection pending" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      client_sock = network.socket.new("127.0.0.1", 8080)
      yielded = false
      server.accept? do |sock|
        yielded = true
        sock.should be_a(VSock::TCP::Socket)
      end
      yielded.should be_true

      client_sock.close
      server.close
    end

    it "accept?(&block) does not yield when no connection pending" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      yielded = false
      server.accept? do |_sock|
        yielded = true
      end
      yielded.should be_false

      server.close
    end
  end

  # NOTE: System provider tests for accept? are not included because Crystal's
  # accept? method requires the fiber scheduler/event loop to be active. When
  # called with no pending connections and no other fibers, it blocks indefinitely
  # waiting for the event loop. This is a fundamental design of Crystal's
  # fiber-based concurrency model.
  # See: https://github.com/crystal-lang/crystal/issues/8376
end
