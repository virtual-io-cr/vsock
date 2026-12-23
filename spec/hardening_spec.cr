require "./spec_helper"

private class TestContextApp
  include VSock::Context
end

describe "Production Hardening" do
  describe VSock::Memory::SharedBuffer do
    it "enforces bounded capacity with backpressure and delivers exact data" do
      buf = VSock::Memory::SharedBuffer.new(max_capacity: 64)
      payload = Bytes.new(1024) { |i| (i % 251).to_u8 }
      received = IO::Memory.new

      writer_done = Channel(Nil).new
      spawn do
        buf.write(payload)
        buf.close
        writer_done.send(nil)
      end

      chunk = Bytes.new(37)
      loop do
        n = buf.read(chunk)
        break if n == 0
        received.write(chunk[0, n])
      end

      writer_done.receive
      received.to_slice.should eq(payload)
    end

    it "has zero lost wakeups under heavy concurrent stress" do
      buf = VSock::Memory::SharedBuffer.new(max_capacity: 128)
      iterations = 500
      msg = "0123456789abcdef".to_slice # 16 bytes
      total_expected = iterations * msg.size

      done = Channel(Nil).new
      spawn do
        iterations.times do
          buf.write(msg)
        end
        buf.close
        done.send(nil)
      end

      total_read = 0
      out = IO::Memory.new(total_expected)
      scratch = Bytes.new(23) # intentionally unaligned with msg.size and capacity
      loop do
        n = buf.read(scratch)
        break if n == 0
        out.write(scratch[0, n])
        total_read += n
      end

      done.receive
      total_read.should eq(total_expected)
      out.to_s.should eq("0123456789abcdef" * iterations)
    end

    it "handles empty dest slice without blocking" do
      buf = VSock::Memory::SharedBuffer.new(64)
      buf.read(Bytes.empty).should eq(0)
      buf.close
    end

    it "supports read_timeout and write_timeout" do
      buf = VSock::Memory::SharedBuffer.new(max_capacity: 8)
      buf.read_timeout = 20.milliseconds
      buf.write_timeout = 20.milliseconds

      expect_raises(IO::TimeoutError, /Read timed out/) do
        buf.read(Bytes.new(8))
      end

      # Fill buffer completely, then next write must time out
      buf.write("12345678".to_slice)
      expect_raises(IO::TimeoutError, /Write timed out/) do
        buf.write("X".to_slice)
      end

      buf.close
    end

    it "wakes blocked writers when closed" do
      buf = VSock::Memory::SharedBuffer.new(max_capacity: 4)
      buf.write("1234".to_slice)

      err_ch = Channel(Exception?).new
      spawn do
        begin
          buf.write("5678".to_slice)
          err_ch.send(nil)
        rescue ex : IO::Error
          err_ch.send(ex)
        end
      end

      Fiber.yield
      buf.close

      err = err_ch.receive
      err.should be_a(IO::Error)
    end
  end

  describe VSock::Memory::LinkedSocket do
    it "supports half-close (close_write sends EOF while reads still work)" do
      a, b = VSock::Memory::LinkedSocket.create_pair
      a.write("hello".to_slice)
      a.close_write

      buf = Bytes.new(16)
      n = b.read(buf)
      String.new(buf[0, n]).should eq("hello")
      b.read(buf).should eq(0) # EOF from a.close_write

      # b can still write to a
      b.write("world".to_slice)
      n2 = a.read(buf)
      String.new(buf[0, n2]).should eq("world")

      a.close
      b.close
    end

    it "propagates read_timeout through TCP::Socket" do
      network = VSock::TCP.memory
      server = network.server.new("127.0.0.1", 0)
      port = server.local_address.port
      port.should be > 0

      spawn do
        begin
          client = server.accept
          sleep 200.milliseconds
          client.close
        rescue IO::Error
        end
      end

      sock = network.socket.new("127.0.0.1", port)
      sock.read_timeout = 20.milliseconds
      expect_raises(IO::TimeoutError) do
        sock.read(Bytes.new(16))
      end

      sock.close
      server.close
    end
  end

  describe VSock::Memory::Gateway do
    it "unbinds TCP listener on close allowing immediate port reuse and closes queued sockets" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)

      server1 = network.server.new("127.0.0.1", 8123)
      queued_client = network.socket.new("127.0.0.1", 8123)

      # Close server1 without accepting queued_client
      server1.close

      # Queued client should see EOF now that server side was drained & closed
      queued_client.read(Bytes.new(8)).should eq(0)
      queued_client.close

      # Port 8123 can be rebound immediately
      server2 = network.server.new("127.0.0.1", 8123)
      server2.local_address.port.should eq(8123)
      server2.close
    end

    it "unbinds UDP socket and Unix listener on close allowing reuse" do
      gateway = VSock::Memory::Gateway.new
      udp_net = VSock::UDP.memory(gateway)
      unix_net = VSock::Unix.memory(gateway)

      u1 = udp_net.socket.new
      u1.bind("127.0.0.1", 9123)
      u1.close

      u2 = udp_net.socket.new
      u2.bind("127.0.0.1", 9123)
      u2.close

      s1 = unix_net.server.new("/tmp/vsock_reuse_test.sock")
      s1.close

      s2 = unix_net.server.new("/tmp/vsock_reuse_test.sock")
      s2.close
    end

    it "drops UDP packets non-blockingly when inbox is full and enforces max datagram size" do
      gateway = VSock::Memory::Gateway.new
      receiver = gateway.bind_udp(::Socket::IPAddress.new("127.0.0.1", 9200), buffer_size: 2)
      sender = gateway.bind_udp(::Socket::IPAddress.new("127.0.0.1", 0))
      dest = ::Socket::IPAddress.new("127.0.0.1", 9200)

      # Sending more than buffer_size must never block
      10.times { |i| sender.send_to("msg-#{i}".to_slice, dest) }

      buf = Bytes.new(64)
      n1, _ = receiver.receive_from(buf)
      String.new(buf[0, n1]).should eq("msg-0")
      n2, _ = receiver.receive_from(buf)
      String.new(buf[0, n2]).should eq("msg-1")

      # Oversized datagram rejected
      expect_raises(IO::Error, /Message too long/) do
        sender.send_to(Bytes.new(65_508), dest)
      end

      sender.close
      receiver.close
    end

    it "enforces configurable listener and socket caps" do
      gateway = VSock::Memory::Gateway.new(max_tcp_listeners: 1, max_udp_sockets: 1, max_unix_listeners: 1)

      t1 = gateway.bind_tcp(::Socket::IPAddress.new("127.0.0.1", 0))
      expect_raises(IO::Error, /Maximum TCP listeners exceeded/) do
        gateway.bind_tcp(::Socket::IPAddress.new("127.0.0.1", 0))
      end
      t1.close

      u1 = gateway.bind_udp(::Socket::IPAddress.new("127.0.0.1", 0))
      expect_raises(IO::Error, /Maximum UDP sockets exceeded/) do
        gateway.bind_udp(::Socket::IPAddress.new("127.0.0.1", 0))
      end
      u1.close

      x1 = gateway.bind_unix("/tmp/vsock_cap_1.sock")
      expect_raises(IO::Error, /Maximum Unix listeners exceeded/) do
        gateway.bind_unix("/tmp/vsock_cap_2.sock")
      end
      x1.close
    end

    it "supports IPv6 wildcard matching for UDP" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)

      server = network.socket.new(::Socket::Family::INET6)
      server.bind("::", 9300)

      client = network.socket.new(::Socket::Family::INET6)
      client.send("v6-hello", to: ::Socket::IPAddress.new("::1", 9300))

      msg, sender = server.receive(64)
      msg.should eq("v6-hello")
      sender.address.should eq("::1")

      client.close
      server.close
    end

    it "supports connect_timeout when listener backlog is full" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::TCP.memory(gateway)
      server = network.server.new("127.0.0.1", 8234, backlog: 1)

      # Fill backlog of 1
      c1 = network.socket.new("127.0.0.1", 8234)

      # Second connect with short timeout must raise IO::TimeoutError
      expect_raises(IO::TimeoutError) do
        network.socket.new("127.0.0.1", 8234, connect_timeout: 20.milliseconds)
      end

      c1.close
      server.close
    end
  end

  describe "Socket lifecycle and Context isolation" do
    it "reports closed? == false on newly created unbound sockets and rejects UDP send after close" do
      tcp_sock = VSock::TCP.memory.socket.new
      tcp_sock.closed?.should be_false
      tcp_sock.close
      tcp_sock.closed?.should be_true

      udp_sock = VSock::UDP.memory.socket.new
      udp_sock.closed?.should be_false
      udp_sock.close
      udp_sock.closed?.should be_true

      expect_raises(IO::Error, /Socket is closed/) do
        udp_sock.send("nope", to: ::Socket::IPAddress.new("127.0.0.1", 9999))
      end

      # Auto-bind populates local_address
      udp_auto = VSock::UDP.memory.socket.new
      udp_auto.send("hi", to: ::Socket::IPAddress.new("127.0.0.1", 9999))
      udp_auto.local_address.port.should be > 0
      udp_auto.close
    end

    it "validates max_message_size in UDP::Socket#receive" do
      udp_sock = VSock::UDP.memory.socket.new
      udp_sock.bind("127.0.0.1", 0)

      expect_raises(ArgumentError) { udp_sock.receive(0) }
      expect_raises(ArgumentError) { udp_sock.receive(-5) }
      expect_raises(ArgumentError) { udp_sock.receive(65_508) }

      udp_sock.close
    end

    it "iterates resolved addresses on TCP connect failure" do
      gateway = VSock::Memory::Gateway.new
      base = VSock::TCP::Providers::Memory.new(gateway)
      resolver = VSock::TCP::Providers::CustomResolver.new(base) do |res|
        res.map_host(
          "multi.example.com",
          ::Socket::IPAddress.new("192.0.2.1", 0),
          ::Socket::IPAddress.new("192.0.2.2", 0),
        )
      end
      network = VSock::TCP::Network.new(resolver)

      # Only the second IP is listening
      server = network.server.new("192.0.2.2", 8080)
      spawn do
        begin
          server.accept.close
        rescue IO::Error
        end
      end

      sock = network.socket.new("multi.example.com", 8080)
      sock.remote_address.address.should eq("192.0.2.2")
      sock.close
      server.close
    end

    it "resolves shadowed socket classes in VSock::Context and isolates providers per fiber" do
      gw1 = VSock::Memory::Gateway.new
      gw2 = VSock::Memory::Gateway.new
      net1 = VSock::TCP.memory(gw1)
      net2 = VSock::TCP.memory(gw2)

      done = Channel(Bool).new

      spawn do
        TestContextApp.with_tcp(net1) do
          srv = TestContextApp::TCPServer.new("127.0.0.1", 7001)
          spawn { srv.accept.close rescue nil }
          cli = TestContextApp::TCPSocket.new("127.0.0.1", 7001)
          cli.close
          srv.close
          done.send(true)
        end
      end

      spawn do
        TestContextApp.with_tcp(net2) do
          # Same port 7001 on separate gateway works simultaneously!
          srv = TestContextApp::TCPServer.new("127.0.0.1", 7001)
          spawn { srv.accept.close rescue nil }
          cli = TestContextApp::TCPSocket.new("127.0.0.1", 7001)
          cli.close
          srv.close
          done.send(true)
        end
      end

      done.receive.should be_true
      done.receive.should be_true
    end
  end
end
