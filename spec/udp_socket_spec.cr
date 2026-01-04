require "./spec_helper"

describe VSock::UDP::Socket do
  describe "with memory provider" do
    it "creates a UDP socket with local address" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.should be_a(VSock::UDP::Socket)
      socket.local_address.address.should eq("0.0.0.0")
      socket.local_address.port.should eq(9000)

      socket.close
    end

    it "creates unbound UDP socket" do
      network = VSock::UDP.memory
      socket = network.socket.new

      socket.should be_a(VSock::UDP::Socket)
      expect_raises(::Socket::Error, "Not bound") do
        socket.local_address
      end

      socket.close
    end

    it "sends data to an address" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      data = "Hello, UDP!".to_slice
      dest = ::Socket::IPAddress.new("192.168.1.1", 8080)
      bytes_sent = socket.send(data, to: dest)

      bytes_sent.should eq(11)

      socket.close
    end

    it "receives data and returns sender address" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      receiver = network.socket.new
      receiver.bind("0.0.0.0", 9000)
      sender_socket = network.socket.new
      sender_socket.bind("0.0.0.0", 8080)

      spawn do
        data = "Test message".to_slice
        dest = ::Socket::IPAddress.new("0.0.0.0", 9000)
        sender_socket.send(data, to: dest)
      end

      Fiber.yield

      buffer = Bytes.new(1024)
      bytes_read, sender = receiver.receive(buffer)

      bytes_read.should eq(12)
      String.new(buffer[0, bytes_read]).should eq("Test message")
      sender.should be_a(::Socket::IPAddress)
      sender.address.should eq("0.0.0.0")
      sender.port.should eq(8080)

      receiver.close
      sender_socket.close
    end

    it "supports read as IO interface" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      receiver = network.socket.new
      receiver.bind("0.0.0.0", 9000)
      sender_socket = network.socket.new
      sender_socket.bind("0.0.0.0", 8081)

      spawn do
        data = "IO test".to_slice
        dest = ::Socket::IPAddress.new("0.0.0.0", 9000)
        sender_socket.send(data, to: dest)
      end

      Fiber.yield

      buffer = Bytes.new(1024)
      bytes_read = receiver.read(buffer)

      bytes_read.should eq(7)
      String.new(buffer[0, bytes_read]).should eq("IO test")

      receiver.close
      sender_socket.close
    end

    it "raises Socket::Error on write when not connected" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      expect_raises(::Socket::Error, /Not connected/) do
        socket.write("test".to_slice)
      end

      socket.close
    end

    it "raises when receiving on unbound socket" do
      network = VSock::UDP.memory
      socket = network.socket.new

      expect_raises(::Socket::Error, "Socket not bound") do
        buffer = Bytes.new(1024)
        socket.receive(buffer)
      end

      socket.close
    end

    it "supports read/close lifecycle" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      receiver = network.socket.new
      receiver.bind("0.0.0.0", 9000)
      sender = network.socket.new
      sender.bind("0.0.0.0", 8080)

      spawn do
        dest = ::Socket::IPAddress.new("0.0.0.0", 9000)
        sender.send("ping".to_slice, to: dest)
      end
      Fiber.yield

      buffer = Bytes.new(4)
      receiver.read(buffer).should eq(4)

      receiver.close
      receiver.closed?.should be_true
      sender.close
    end

    it "tracks closed state" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.closed?.should be_false
      socket.close
      socket.closed?.should be_true
    end

    it "can close multiple times safely" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.close
      socket.close # Should not raise
      socket.closed?.should be_true
    end

    it "sends data to IPv6 address" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      socket = network.socket.new(::Socket::Family::INET6)
      socket.bind("::1", 9000)

      data = "Hello, IPv6!".to_slice
      dest = ::Socket::IPAddress.new("::1", 8080)
      bytes_sent = socket.send(data, to: dest)

      bytes_sent.should eq(12)

      socket.close
    end

    it "supports join_group without error on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      multicast_addr = ::Socket::IPAddress.new("224.0.0.1", 9000)
      socket.join_group(multicast_addr)

      socket.close
    end

    it "supports leave_group without error on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      multicast_addr = ::Socket::IPAddress.new("224.0.0.1", 9000)
      socket.leave_group(multicast_addr)

      socket.close
    end

    it "returns false for multicast_loopback? on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_loopback?.should be_false

      socket.close
    end

    it "accepts multicast_loopback= on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_loopback = true

      socket.close
    end

    it "returns default for multicast_hops on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_hops.should eq(1)

      socket.close
    end

    it "accepts multicast_hops= on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_hops = 5

      socket.close
    end

    it "supports multicast_interface with index on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_interface = 1_u32

      socket.close
    end

    it "supports multicast_interface= on mock sockets" do
      network = VSock::UDP.memory
      socket = network.socket.new
      socket.bind("0.0.0.0", 9000)

      socket.multicast_interface = 1_u32
      socket.multicast_interface.should eq(1_u32)

      socket.close
    end
  end
end
