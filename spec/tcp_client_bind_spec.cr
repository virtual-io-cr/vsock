require "./spec_helper"

private def ip(address : String, port : Int32 = 0) : Socket::IPAddress
  Socket::IPAddress.new(address, port)
end

# A middleware written before clients could be bound: it only knows `#connect`.
private class OldFilter < VSock::TCP::Providers::DelegatingProvider
  def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
    raise VSock::Middleware::ConnectionDenied.new("no")
  end
end

{
  "System" => -> { VSock::TCP::Providers::System.new.as(VSock::TCP::Provider) },
  "Memory" => -> { VSock::TCP::Providers::Memory.new.as(VSock::TCP::Provider) },
}.each do |name, create|
  describe "binding a TCP client with the #{name} provider" do
    it "chooses a port at bind, and connects from it" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      socket = network.socket.new
      socket.bind(ip("127.0.0.1"))
      local = socket.local_address
      local.address.should eq("127.0.0.1")
      local.port.should be > 0

      socket.connect(server.local_address)
      peer = server.accept
      socket.local_address.should eq(local)
      peer.remote_address.should eq(local)
      socket.remote_address.should eq(server.local_address)

      socket.puts "hello"
      peer.gets.should eq("hello")
      peer.puts "bye"
      socket.gets.should eq("bye")
    ensure
      socket.try &.close
      peer.try &.close
      server.try &.close
    end

    it "connects from the port asked for" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      free = network.server.new("127.0.0.1", 0)
      local = free.local_address
      free.close

      socket = network.socket.new
      socket.bind(local)
      socket.connect(server.local_address)
      peer = server.accept
      peer.remote_address.should eq(local)
    ensure
      socket.try &.close
      peer.try &.close
      server.try &.close
    end

    it "connects from a real address when bound to the wildcard address" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      socket = network.socket.new
      socket.bind(ip("0.0.0.0"))
      port = socket.local_address.port
      socket.connect(server.local_address)
      peer = server.accept
      peer.remote_address.should eq(ip("127.0.0.1", port))
      socket.local_address.should eq(ip("127.0.0.1", port))
    ensure
      socket.try &.close
      peer.try &.close
      server.try &.close
    end

    it "keeps timeouts set before connecting" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      socket = network.socket.new
      socket.read_timeout = 20.milliseconds
      socket.bind(ip("127.0.0.1"))
      socket.connect(server.local_address)
      peer = server.accept
      expect_raises(IO::TimeoutError) { socket.read_byte }
    ensure
      socket.try &.close
      peer.try &.close
      server.try &.close
    end

    it "does not bind to an address in use" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      first = network.socket.new
      first.bind(ip("127.0.0.1"))
      second = network.socket.new
      expect_raises(IO::Error, /in use/i) { second.bind(first.local_address) }
      expect_raises(IO::Error, /in use/i) { second.bind(server.local_address) }
      expect_raises(IO::Error, /in use/i) { network.server.new("127.0.0.1", first.local_address.port) }
    ensure
      first.try &.close
      second.try &.close
      server.try &.close
    end

    it "frees the address when a bound socket is closed without connecting" do
      network = VSock::TCP::Network.new(create.call)
      first = network.socket.new
      first.bind(ip("127.0.0.1"))
      local = first.local_address
      first.close
      second = network.socket.new
      second.bind(local)
      second.local_address.should eq(local)
    ensure
      first.try &.close
      second.try &.close
    end

    it "does not bind twice, after connecting, or once closed" do
      network = VSock::TCP::Network.new(create.call)
      server = network.server.new("127.0.0.1", 0)
      socket = network.socket.new
      socket.bind(ip("127.0.0.1"))
      expect_raises(Socket::Error, "Already bound") { socket.bind(ip("127.0.0.1")) }
      socket.connect(server.local_address)
      expect_raises(Socket::Error, "Already connected") { socket.bind(ip("127.0.0.1")) }
      socket.close
      expect_raises(IO::Error, "Socket is closed") { socket.bind(ip("127.0.0.1")) }
    ensure
      socket.try &.close
      server.try &.close
    end

    it "does not connect to an address of the other family" do
      network = VSock::TCP::Network.new(create.call)
      socket = network.socket.new
      socket.bind(ip("127.0.0.1"))
      expect_raises(IO::Error) { socket.connect(ip("::1", 80)) }
    ensure
      socket.try &.close
    end
  end
end

describe "binding a TCP client in memory" do
  it "frees the address when the connection is closed" do
    network = VSock::TCP.memory
    server = network.server.new("127.0.0.1", 0)
    local = ip("127.0.0.1", 5000)
    2.times do
      socket = network.socket.new
      socket.bind(local)
      socket.connect(server.local_address)
      server.accept.remote_address.should eq(local)
      other = network.socket.new
      expect_raises(IO::Error, /in use/) { other.bind(local) }
      socket.close
    end
    server.close
  end

  it "keeps the address when connecting fails, and can try again" do
    network = VSock::TCP.memory
    socket = network.socket.new
    socket.bind(ip("127.0.0.1", 5000))
    expect_raises(IO::Error, /refused/) { socket.connect(ip("127.0.0.1", 80)) }
    socket.local_address.should eq(ip("127.0.0.1", 5000))
    server = network.server.new("127.0.0.1", 80)
    socket.connect(server.local_address)
    server.accept.remote_address.should eq(ip("127.0.0.1", 5000))
    socket.close
    server.close
  end

  it "takes a wildcard address for all addresses of the port" do
    network = VSock::TCP.memory
    socket = network.socket.new
    socket.bind(ip("0.0.0.0", 5000))
    other = network.socket.new
    expect_raises(IO::Error, /in use/) { other.bind(ip("127.0.0.1", 5000)) }
    socket.close
    other.bind(ip("127.0.0.1", 5000))
    expect_raises(IO::Error, /in use/) { network.socket.new.bind(ip("0.0.0.0", 5000)) }
    other.close
  end
end

describe "binding a TCP client through middleware" do
  it "passes through every built-in middleware" do
    log = IO::Memory.new
    provider = VSock::TCP::Providers::Memory.new.as(VSock::TCP::Provider)
    provider = VSock::TCP::Providers::CustomResolver.new(provider)
    provider = VSock::TCP::Providers::Filtering.new(provider)
    provider = VSock::TCP::Providers::Latency.new(provider, connect_delay: 1.millisecond)
    provider = VSock::TCP::Providers::Logging.new(provider, log_io: log)
    network = VSock::TCP::Network.new(provider)
    server = network.server.new("127.0.0.1", 80)
    socket = network.socket.new
    socket.bind(ip("127.0.0.1", 5000))
    socket.connect(server.local_address)
    server.accept.remote_address.should eq(ip("127.0.0.1", 5000))
    log.to_s.should contain("BIND CLIENT 127.0.0.1:5000")
    log.to_s.should contain("CONNECTED to 127.0.0.1:80")
    socket.close
    server.close
  end

  it "logs failures" do
    log = IO::Memory.new
    network = VSock::TCP::Network.new(VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::Memory.new, log_io: log))
    server = network.server.new("127.0.0.1", 80)
    socket = network.socket.new
    expect_raises(IO::Error) { socket.bind(server.local_address) }
    socket.bind(ip("127.0.0.1", 5000))
    expect_raises(IO::Error) { socket.connect(ip("127.0.0.1", 81)) }
    log.to_s.should contain("BIND CLIENT FAILED 127.0.0.1:80")
    log.to_s.should contain("CONNECT FAILED 127.0.0.1:81")
    server.close
  end

  it "waits for the connect delay" do
    provider = VSock::TCP::Providers::Latency.new(VSock::TCP::Providers::Memory.new, connect_delay: 20.milliseconds)
    network = VSock::TCP::Network.new(provider)
    server = network.server.new("127.0.0.1", 80)
    socket = network.socket.new
    socket.bind(ip("127.0.0.1"))
    Time.measure { socket.connect(server.local_address) }.should be >= 20.milliseconds
    server.close
  end

  it "applies the filter rules to the destination of a bound socket" do
    base = VSock::TCP::Providers::Memory.new
    server = VSock::TCP::Network.new(base).server.new("10.0.0.1", 80)
    filter = VSock::TCP::Providers::Filtering.new(base) do |rules|
      rules.block_private_networks!
      rules.block_port(25)
    end
    network = VSock::TCP::Network.new(filter)
    socket = network.socket.new
    # The address of the machine itself is no destination, so it may be private.
    socket.bind(ip("127.0.0.1", 5000))
    expect_raises(VSock::Middleware::ConnectionDenied, "Host blocked") { socket.connect(server.local_address) }
    expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked") { socket.connect(ip("8.8.8.8", 25)) }
    expect_raises(VSock::Middleware::ConnectionDenied, "Port blocked") { network.socket.new.bind(ip("127.0.0.1", 25)) }
    socket.close
    server.close
  end

  it "never bypasses a middleware which does not know bound sockets" do
    base = VSock::TCP::Providers::Memory.new
    server = VSock::TCP::Network.new(base).server.new("127.0.0.1", 80)
    socket = VSock::TCP::Network.new(OldFilter.new(base)).socket.new
    expect_raises(NotImplementedError) { socket.bind(ip("127.0.0.1")) }
    expect_raises(NotImplementedError) do
      OldFilter.new(base).connect_client(base.bind_client(ip("127.0.0.1")), server.local_address, nil)
    end
    expect_raises(VSock::Middleware::ConnectionDenied) { socket.connect(server.local_address) }
    server.close
  end
end
