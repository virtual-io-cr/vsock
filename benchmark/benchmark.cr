require "../src/vsock"
require "benchmark"

# Test data for socket I/O
SMALL_DATA  = Bytes.new(1024)      # 1 KB
MEDIUM_DATA = Bytes.new(102_400)   # 100 KB
LARGE_DATA  = Bytes.new(1_048_576) # 1 MB

# Provider setup
record ProviderConfig,
  name : String,
  tcp : VSock::TCP::Network,
  udp : VSock::UDP::Network

# Benchmark a specific operation across all providers
def benchmark_operation(name : String, providers : Array(ProviderConfig), warmup = 0.5.seconds, calculation = 2.seconds, &block : ProviderConfig -> Nil)
  puts "\n#{"=" * 80}"
  puts "#{name}"
  puts "=" * 80

  Benchmark.ips(warmup: warmup, calculation: calculation) do |x|
    providers.each do |config|
      x.report(config.name) do
        block.call(config)
      end
    end
  end
end

# macOS frees closed sockets later than this can open new ones, and then has no
# buffers left. Waits until it has caught up.
def with_buffers(& : -> T) : T forall T
  loop do
    return yield
  rescue ex : ::Socket::Error
    raise ex unless ex.os_error == Errno::ENOBUFS
    sleep 10.milliseconds
  end
end

# Main
puts "VSock Provider Benchmarks"
puts "=" * 80
puts "\nComparing operations across providers"
puts "System provider is the baseline (uses real OS sockets)\n"

# Setup providers
tcp_memory_gateway = VSock::Memory::Gateway.new
udp_memory_gateway = VSock::Memory::Gateway.new

# Add wrapper providers wrapping Memory
null_io = File.open("/dev/null", "w")
at_exit { null_io.close }

tcp_memory_provider = VSock::TCP::Providers::Memory.new(tcp_memory_gateway)
udp_memory_provider = VSock::UDP::Providers::Memory.new(udp_memory_gateway)

providers = [
  ProviderConfig.new("System", VSock::TCP.system, VSock::UDP.system),
  ProviderConfig.new("Memory", VSock::TCP.memory(tcp_memory_gateway), VSock::UDP.memory(udp_memory_gateway)),
  ProviderConfig.new(
    "Memory+Filtering",
    VSock::TCP::Network.new(
      VSock::TCP::Providers::Filtering.new(tcp_memory_provider) do |filter|
        filter.block_host("198.51.100.1")
      end
    ),
    VSock::UDP::Network.new(
      VSock::UDP::Providers::Filtering.new(udp_memory_provider).tap(&.block_host("198.51.100.1"))
    )
  ),
  ProviderConfig.new(
    "Memory+Logging",
    VSock::TCP::Network.new(VSock::TCP::Providers::Logging.new(tcp_memory_provider, null_io, "[VSock]")),
    VSock::UDP::Network.new(
      VSock::UDP::Providers::Logging.new(udp_memory_provider).tap(&.log_io=(null_io))
    )
  ),
  ProviderConfig.new(
    "Memory+Latency",
    VSock::TCP::Network.new(
      VSock::TCP::Providers::Latency.new(
        tcp_memory_provider,
        connect_delay: 1.milliseconds,
        resolve_delay: 0.5.milliseconds,
        accept_delay: 0.milliseconds
      )
    ),
    VSock::UDP::Network.new(
      VSock::UDP::Providers::Latency.new(udp_memory_provider).tap do |latency|
        latency.operation_delay = 0.1.milliseconds
        latency.resolve_delay = 0.5.milliseconds
      end
    )
  ),
  ProviderConfig.new(
    "Memory+CustomResolver",
    VSock::TCP::Network.new(
      VSock::TCP::Providers::CustomResolver.new(tcp_memory_provider) do |resolver|
        resolver.map_host("api.local", "10.0.0.1")
        resolver.map_host("db.local", "10.0.0.2")
      end
    ),
    VSock::UDP::Network.new(
      VSock::UDP::Providers::CustomResolver.new(udp_memory_provider).tap do |custom_resolver|
        custom_resolver.map_host("api.local", "10.0.0.1")
        custom_resolver.map_host("db.local", "10.0.0.2")
      end
    )
  ),
]

puts "Providers configured: #{providers.size}"
puts "  - #{providers.map(&.name).join("\n  - ")}\n"

# DNS Resolution
benchmark_operation("resolve (localhost)", providers) do |config|
  config.tcp.provider.resolve("localhost")
end

benchmark_operation("resolve (example.com)", providers) do |config|
  config.tcp.provider.resolve("example.com")
end

benchmark_operation("resolve (custom mapping)", providers) do |config|
  config.tcp.provider.resolve("api.local")
end

# TCP Operations
benchmark_operation("tcp.server.new(host, port) + close", providers) do |config|
  if config.name == "System"
    with_buffers { config.tcp.server.new("127.0.0.1", 0) }.close
  else
    # Avoid exhausting the in-memory gateway ephemeral port range.
    server_port = 20_000
    loop do
      server = config.tcp.server.new("127.0.0.1", server_port)
      server.close
      break
    rescue IO::Error
      server_port += 1
    end
  end
end

# Create servers for each provider before benchmark (excluding System due to port exhaustion)
connect_providers = providers.reject { |cfg| cfg.name == "System" }
servers = {} of String => {VSock::TCP::Server, Int32}
connect_providers.each_with_index do |config, index|
  server_port = 20_100 + index

  loop do
    server = config.tcp.server.new("127.0.0.1", server_port)
    bound_port = server.local_address.port
    servers[config.name] = {server, bound_port}

    # Spawn accept loop for this server
    spawn do
      loop do
        client = server.accept
        client.close
      rescue IO::Error
        break # Server closed
      rescue Channel::ClosedError
        break
      end
    end

    break
  rescue IO::Error
    server_port += connect_providers.size
  end
end

benchmark_operation("tcp.socket.new(host, port) + close", connect_providers) do |config|
  _server, port = servers[config.name]
  socket = config.tcp.socket.new("127.0.0.1", port)
  socket.close
end

# Close all servers after benchmark
servers.each_value do |(server, _port)|
  server.close
end

# UDP Operations
benchmark_operation("udp.socket.new + close", providers) do |config|
  with_buffers { config.udp.socket.new }.close
end

benchmark_operation("udp.socket.new(host, port) + close", providers) do |config|
  if config.name == "System"
    with_buffers { config.udp.socket.new("127.0.0.1", 0) }.close
  else
    port = 21_000
    loop do
      socket = config.udp.socket.new("127.0.0.1", port)
      socket.close
      break
    rescue IO::Error
      port += 1
    end
  end
end

benchmark_operation("udp send+receive small (1 KB)", providers) do |config|
  server = config.udp.socket.new
  client = config.udp.socket.new

  if config.name == "System"
    server.bind("127.0.0.1", 0)
    client.bind("127.0.0.1", 0)
  else
    # Avoid exhausting the in-memory gateway ephemeral port range.
    base_port = 22_000
    loop do
      server.bind("127.0.0.1", base_port)
      break
    rescue IO::Error
      base_port += 2
    end

    loop do
      client.bind("127.0.0.1", base_port + 1)
      break
    rescue IO::Error
      base_port += 2
    end
  end

  server_port = server.local_address.port

  dest = ::Socket::IPAddress.new("127.0.0.1", server_port)
  client.send(SMALL_DATA, to: dest)

  buffer = Bytes.new(SMALL_DATA.size)
  server.receive(buffer)

  client.close
  server.close
end

# UDP send+receive medium removed - exceeds max datagram size (typically 64KB)

puts "\n#{"=" * 80}"
puts "Benchmark Complete!"
puts "=" * 80
