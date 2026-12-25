require "../spec_helper"

describe VSock::TCP::Providers::System do
  describe "#connect" do
    it "connects to a local server" do
      real_server = TCPServer.new("127.0.0.1", 0)
      port = real_server.local_address.port

      spawn do
        client = real_server.accept
        client.puts "hello from server"
        client.close
      end

      network = VSock::TCP.system
      socket = network.socket.new("127.0.0.1", port)

      socket.gets.should eq("hello from server")

      socket.close
      real_server.close
    end
  end

  describe "#connect" do
    it "raises on connection refused" do
      network = VSock::TCP.system
      expect_raises(Socket::ConnectError) do
        network.socket.new("127.0.0.1", 59999)
      end
    end
  end

  describe "#bind and #accept" do
    it "creates real TCP server" do
      network = VSock::TCP.system
      server = network.server.new("127.0.0.1", 0)

      server.local_address.port.should be > 0

      server.close
    end

    it "takes a port again while old connections of it linger" do
      network = VSock::TCP.system
      server = network.server.new("127.0.0.1", 0)
      address = server.local_address
      client = network.socket.new("127.0.0.1", address.port)
      peer = server.accept
      # The side that closes first keeps the port in the TIME_WAIT state.
      peer.close
      client.gets_to_end.should eq("")
      client.close
      server.close

      again = network.server.new("127.0.0.1", address.port)
      again.local_address.should eq(address)
      again.close
    end

    it "does not share a port with a live server" do
      network = VSock::TCP.system
      server = network.server.new("127.0.0.1", 0)
      port = server.local_address.port
      expect_raises(Socket::Error, /in use/) { network.server.new("127.0.0.1", port) }
      expect_raises(Socket::Error, /in use/) { network.server.new("127.0.0.1", port, reuse_port: true) }

      # Only SO_REUSEADDR is set by default, never SO_REUSEPORT.
      listener = VSock::TCP::Providers::System.new.bind(Socket::IPAddress.new("127.0.0.1", 0), 1, false).as(TCPServer)
      listener.reuse_address?.should be_true
      listener.reuse_port?.should be_false
      listener.close
      server.close
    end

    it "accepts real connections and exchanges data" do
      network = VSock::TCP.system
      server = network.server.new("127.0.0.1", 0)
      port = server.local_address.port
      response_channel = Channel(String).new

      spawn do
        client = server.accept
        msg = client.gets
        client.puts "echo: #{msg}"
        client.close
      end

      spawn do
        client_sock = TCPSocket.new("127.0.0.1", port)
        client_sock.puts "test message"
        response_channel.send(client_sock.gets || "")
        client_sock.close
      end

      response = response_channel.receive
      response.should eq("echo: test message")

      server.close
    end
  end

  describe "UDP" do
    it "creates unbound UDP socket" do
      network = VSock::UDP.system
      socket = network.socket.new
      socket.bind("0.0.0.0", 0)

      socket.should be_a(VSock::UDP::Socket)
      socket.local_address.address.should eq("0.0.0.0")
      socket.local_address.port.should be > 0

      socket.close
    end

    it "creates bound UDP socket" do
      network = VSock::UDP.system
      socket = network.socket.new
      socket.bind("127.0.0.1", 0) # 0 = random port

      socket.should be_a(VSock::UDP::Socket)
      socket.local_address.address.should eq("127.0.0.1")
      socket.local_address.port.should be > 0

      socket.close
    end

    it "sends and receives real UDP datagrams" do
      network = VSock::UDP.system

      server = network.socket.new
      server.bind("127.0.0.1", 0)
      server_port = server.local_address.port

      client = network.socket.new
      client.bind("127.0.0.1", 0)

      dest = ::Socket::IPAddress.new("127.0.0.1", server_port)
      bytes_sent = client.send("ping".to_slice, to: dest)
      bytes_sent.should eq(4)

      # Server receives
      buffer = Bytes.new(1024)
      bytes_read, sender = server.receive(buffer)

      String.new(buffer[0, bytes_read]).should eq("ping")
      sender.address.should eq("127.0.0.1")
      sender.port.should eq(client.local_address.port)

      client.close
      server.close
    end

    it "sends and receives bidirectionally" do
      network = VSock::UDP.system

      socket_a = network.socket.new
      socket_a.bind("127.0.0.1", 0)
      socket_b = network.socket.new
      socket_b.bind("127.0.0.1", 0)

      port_a = socket_a.local_address.port
      port_b = socket_b.local_address.port

      # A sends to B
      socket_a.send("hello from A".to_slice, to: ::Socket::IPAddress.new("127.0.0.1", port_b))

      # B receives from A
      buffer = Bytes.new(1024)
      bytes, _ = socket_b.receive(buffer)
      String.new(buffer[0, bytes]).should eq("hello from A")

      # B sends to A
      socket_b.send("hello from B".to_slice, to: ::Socket::IPAddress.new("127.0.0.1", port_a))

      # A receives from B
      bytes, _ = socket_a.receive(buffer)
      String.new(buffer[0, bytes]).should eq("hello from B")

      socket_a.close
      socket_b.close
    end
  end

  describe "#resolve" do
    # Note: resolve exists on both TCP and UDP providers; we cover TCP here.

    it "resolves localhost" do
      provider = VSock::TCP::Providers::System.new
      addresses = provider.resolve("localhost")

      addresses.should_not be_empty
      # Should contain either 127.0.0.1 or ::1 or both
      ipv4 = addresses.any? { |addr| addr.address == "127.0.0.1" }
      ipv6 = addresses.any? { |addr| addr.address == "::1" }
      (ipv4 || ipv6).should be_true
    end

    it "resolves IP addresses" do
      provider = VSock::TCP::Providers::System.new
      addresses = provider.resolve("127.0.0.1")

      addresses.should_not be_empty
      addresses.first.address.should eq("127.0.0.1")
      addresses.first.family.should eq(::Socket::Family::INET)
    end

    it "resolves IPv6 addresses" do
      provider = VSock::TCP::Providers::System.new
      addresses = provider.resolve("::1")

      addresses.should_not be_empty
      addresses.first.address.should eq("::1")
      addresses.first.family.should eq(::Socket::Family::INET6)
    end

    it "returns empty array on invalid hostname" do
      provider = VSock::TCP::Providers::System.new
      addresses = provider.resolve("this-hostname-should-never-exist-12345.invalid")

      addresses.should be_empty
    end
  end
end
