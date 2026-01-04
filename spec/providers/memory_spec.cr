require "../spec_helper"

describe "Memory providers" do
  describe "TCP" do
    it "routes connections through virtual network" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)

      server = network.server.new("0.0.0.0", 8080)
      server_channel = Channel(String).new

      spawn do
        client = server.accept
        msg = Bytes.new(4)
        client.read(msg)
        server_channel.send(String.new(msg))
        client.write("pong".to_slice)
        client.close
      end

      # Connect client
      client = network.socket.new("127.0.0.1", 8080)
      client.write("ping".to_slice)

      # Verify server got message
      server_channel.receive.should eq("ping")

      # Verify client gets response
      response = Bytes.new(4)
      client.read(response)
      String.new(response).should eq("pong")

      client.close
      server.close
    end

    it "creates TCP socket with correct addresses" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("0.0.0.0", 8080)

      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      socket = network.socket.new("127.0.0.1", 8080)

      socket.should be_a(VSock::TCP::Socket)
      socket.remote_address.address.should eq("127.0.0.1")
      socket.remote_address.port.should eq(8080)
      socket.local_address.address.should eq("127.0.0.1")
      socket.local_address.port.should be >= 49152

      socket.close
      server.close
    end

    it "creates different local ports for multiple connections" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("0.0.0.0", 8080)

      spawn do
        begin
          2.times { server.accept }
        rescue IO::Error
        end
      end

      socket1 = network.socket.new("127.0.0.1", 8080)
      socket2 = network.socket.new("127.0.0.1", 8080)

      socket1.local_address.port.should_not eq(socket2.local_address.port)

      socket1.close
      socket2.close
      server.close
    end

    it "raises on connect with no listener" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)

      expect_raises(IO::Error, "Connection refused") do
        network.socket.new("localhost", 9999)
      end
    end

    it "creates server that accepts connections" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("0.0.0.0", 8080)

      spawn do
        network.socket.new("127.0.0.1", 8080)
      end

      client = server.accept
      client.should be_a(VSock::TCP::Socket)

      client.close
      server.close
    end

    it "respects custom backlog parameter" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("127.0.0.1", 3000, backlog: 256)

      server.should be_a(VSock::TCP::Server)
      server.local_address.port.should eq(3000)

      server.close
    end

    it "matches wildcard listeners" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("0.0.0.0", 8080)

      spawn {
        begin
          server.accept
        rescue IO::Error
        end
      }

      # Should match wildcard listener
      client = network.socket.new("127.0.0.1", 8080)
      client.should be_a(VSock::TCP::Socket)

      client.close
      server.close
    end
  end

  describe "UDP" do
    it "creates unbound UDP socket" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      socket = network.socket.new

      expect_raises(::Socket::Error, "Not bound") do
        socket.local_address
      end

      socket.close
    end

    it "creates bound UDP socket" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      socket = network.socket.new
      socket.bind("127.0.0.1", 9000)

      socket.should be_a(VSock::UDP::Socket)
      socket.local_address.address.should eq("127.0.0.1")
      socket.local_address.port.should eq(9000)

      socket.close
    end

    it "routes UDP datagrams between sockets" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)

      server = network.socket.new
      server.bind("127.0.0.1", 5353)

      client = network.socket.new
      client.bind("127.0.0.1", 0)

      dest = ::Socket::IPAddress.new("127.0.0.1", 5353)
      bytes_sent = client.send("ping".to_slice, to: dest)
      bytes_sent.should eq(4)

      buffer = Bytes.new(1024)
      bytes_read, sender = server.receive(buffer)

      String.new(buffer[0, bytes_read]).should eq("ping")
      sender.port.should eq(client.local_address.port)

      server.close
      client.close
    end

    it "UDP send to nonexistent address is silently dropped" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      client = network.socket.new
      client.bind("127.0.0.1", 0)

      dest = ::Socket::IPAddress.new("10.0.0.99", 9999)
      bytes = client.send("hello".to_slice, to: dest)
      bytes.should eq(5)

      client.close
    end

    it "matches wildcard UDP listeners" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)

      server = network.socket.new
      server.bind("0.0.0.0", 5353)
      client = network.socket.new
      client.bind("127.0.0.1", 0)

      dest = ::Socket::IPAddress.new("127.0.0.1", 5353)
      client.send("test".to_slice, to: dest)

      buffer = Bytes.new(1024)
      bytes_read, _ = server.receive(buffer)
      String.new(buffer[0, bytes_read]).should eq("test")

      server.close
      client.close
    end
  end

  describe "#resolve" do
    it "resolves localhost to 127.0.0.1" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      addresses = network.provider.resolve("localhost")

      addresses.should_not be_empty
      addresses.size.should eq(1)
      addresses.first.address.should eq("127.0.0.1")
      addresses.first.family.should eq(::Socket::Family::INET)
    end

    it "resolves ::1 to itself" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      addresses = network.provider.resolve("::1")

      addresses.should_not be_empty
      addresses.size.should eq(1)
      addresses.first.address.should eq("::1")
      addresses.first.family.should eq(::Socket::Family::INET6)
    end

    it "resolves arbitrary hostnames to mock IP" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      addresses = network.provider.resolve("example.com")

      addresses.should_not be_empty
      addresses.size.should eq(1)
      addresses.first.address.should eq("192.0.2.1")
      addresses.first.family.should eq(::Socket::Family::INET)
    end

    it "resolves different hostnames to same mock IP" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      addr1 = network.provider.resolve("example.com").first
      addr2 = network.provider.resolve("another.com").first

      addr1.address.should eq(addr2.address)
    end
  end
end
