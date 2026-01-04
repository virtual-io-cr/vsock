require "./spec_helper"

describe "Concurrency" do
  describe "with memory provider" do
    it "handles multiple concurrent TCP connections" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      write_done = Channel(Nil).new

      # Server echoes data back
      spawn do
        begin
          client = server.accept
          buffer = Bytes.new(1024)
          bytes_read = client.read(buffer)
          client.write(buffer[0, bytes_read])
          client.flush
          client.close
        rescue IO::Error
          # Socket closed
        end
      end

      socket = network.socket.new("127.0.0.1", 8080)

      # Write in one fiber
      spawn do
        socket.write("Hello concurrent world!".to_slice)
        socket.flush
        write_done.send(nil)
      end

      # Read in another fiber (wait for write to complete first)
      write_done.receive
      buffer = Bytes.new(1024)
      bytes_read = socket.read(buffer)

      String.new(buffer[0, bytes_read]).should eq("Hello concurrent world!")

      socket.close
      server.close
    end

    it "handles socket close properly" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)

      transfer_count = 0
      mutex = Mutex.new

      # Server accepts and counts transfers
      spawn do
        3.times do
          begin
            client = server.accept
            buffer = Bytes.new(1024)
            client.read(buffer)
            mutex.synchronize { transfer_count += 1 }
            client.close
          rescue IO::Error
            break
          end
        end
      end

      # Create 3 concurrent connections that each send data
      spawn do
        sock = network.socket.new("127.0.0.1", 8080)
        sock.write("Data1".to_slice)
        sock.flush
        sock.close
      end

      spawn do
        sock = network.socket.new("127.0.0.1", 8080)
        sock.write("Data2".to_slice)
        sock.flush
        sock.close
      end

      spawn do
        sock = network.socket.new("127.0.0.1", 8080)
        sock.write("Data3".to_slice)
        sock.flush
        sock.close
      end

      # Wait for all transfers
      sleep 0.05.seconds

      mutex.synchronize { transfer_count.should eq(3) }

      server.close
    end

    it "handles rapid connection and disconnection cycles" do
      network = VSock::TCP.memory
      server = network.server.new("0.0.0.0", 8080)
      successful_cycles = 0
      mutex = Mutex.new
      done = Channel(Nil).new

      # Server accepts and immediately closes
      spawn do
        20.times do
          begin
            client = server.accept
            mutex.synchronize { successful_cycles += 1 }
            client.close
          rescue ex : IO::Error
            # Server closed
            break
          end
        end
        done.send(nil)
      end

      # Rapidly connect and disconnect
      clients = [] of VSock::TCP::Socket
      20.times do
        begin
          client = network.socket.new("127.0.0.1", 8080)
          clients << client
        rescue IO::Error
          # Connection might fail if server is busy
        end
        Fiber.yield
      end

      # Wait for server to finish
      done.receive

      mutex.synchronize { successful_cycles.should eq(20) }

      clients.each { |client| client.close rescue nil }
      server.close
    end

    it "handles concurrent UDP send operations" do
      gateway = VSock::Memory::Gateway.new
      network = VSock::UDP.memory(gateway)
      receiver = network.socket.new
      receiver.bind("0.0.0.0", 9000)
      messages_received = 0
      mutex = Mutex.new

      # Receiver counts messages
      spawn do
        10.times do
          buffer = Bytes.new(1024)
          receiver.receive(buffer)
          mutex.synchronize { messages_received += 1 }
        end
      end

      # Multiple senders
      10.times do |i|
        spawn do
          sender = network.socket.new
          sender.bind("0.0.0.0", 9001 + i)
          dest = ::Socket::IPAddress.new("0.0.0.0", 9000)
          sender.send("Message #{i}".to_slice, to: dest)
          sender.close
        end
      end

      # Wait for all messages
      sleep 0.05.seconds

      mutex.synchronize { messages_received.should eq(10) }

      receiver.close
    end
  end
end
