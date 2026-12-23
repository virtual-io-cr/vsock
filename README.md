# VSock - Virtual Socket abstraction for Crystal

[![CI](https://github.com/virtual-io-cr/vsock/actions/workflows/ci.yml/badge.svg)](https://github.com/virtual-io-cr/vsock/actions/workflows/ci.yml)

A flexible, pluggable, sandbox-hardened socket provider abstraction for Crystal.

VSock lets you swap the implementation behind TCP/UDP/Unix socket operations without changing call sites. This is useful for:

- **Testing** network code with an in-memory provider (no real I/O)
- **Sandboxing** with DNS, CIDR, IPv4-mapped IPv6, port, and Unix path allow/block rules
- **Observability and simulation** via composable middleware (logging, latency, custom DNS)

## Features

- **Category-Based Design**: Separate TCP, UDP, and Unix socket subsystems
- **Multiple Providers**: System (real sockets) and Memory (in-memory virtual network with bounded ring buffers, backpressure, half-close, and timeouts)
- **Sandbox-Hardened Filtering**: Canonical IP + CIDR matching (unwraps `::ffff:0:0/96`), `block_private_networks!`, pre-DNS `resolve` filtering, `bind`/`connect`/`send` enforcement, and canonicalized Unix path allowlists
- **High-Performance Concurrency**: Built with lock-free-fast-path `Atomic` ring buffers, per-protocol `Sync::RWLock` routing tables, and `Channel` wakeups (zero `Mutex`)
- **Fiber-Local Context Mixin**: Transparent replacement of Crystal's socket types with `with_tcp`/`with_udp`/`with_unix` fiber-local scoping
- **API Parity**: Virtual types match Crystal's socket APIs

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     vsock:
       github: virtual-io-cr/vsock
   ```

2. Run `shards install`

## Usage

### Context-Based Usage (Recommended)

The Context mixin provides transparent replacement of Crystal's socket types:

```crystal
require "vsock"

class MyApp
  include VSock::Context

  # Configure providers (defaults to system if not set)
  self.tcp = VSock::TCP.memory  # Use memory provider for testing

  def run
    # TCPSocket and TCPServer here use the configured provider
    server = TCPServer.new("127.0.0.1", 8080)
    client = TCPSocket.new("127.0.0.1", 8080)

    peer = server.accept
    client.puts "hello"
    peer.gets # => "hello\n"

    client.close
    peer.close
    server.close
  end
end
```

### Category-Based Usage

Use categories directly for more control:

```crystal
require "vsock"

# Create a TCP network with the system provider
tcp = VSock::TCP.system
socket = tcp.socket.new("example.com", 80)
socket.puts "GET / HTTP/1.0\r\n\r\n"
response = socket.gets
socket.close

# Create a UDP network with the memory provider
udp = VSock::UDP.memory
sock1 = udp.socket.new
sock1.bind("127.0.0.1", 5000)

sock2 = udp.socket.new
sock2.send("hello", to: Socket::IPAddress.new("127.0.0.1", 5000))

message, sender = sock1.receive
puts message # => "hello"
```

### In-Memory Provider (Testing)

```crystal
require "vsock"

# Share a gateway for cross-category coordination
gateway = VSock::Memory::Gateway.new

tcp = VSock::TCP.memory(gateway)
udp = VSock::UDP.memory(gateway)
unix = VSock::Unix.memory(gateway)

# TCP connections are routed through the virtual network
server = tcp.server.new("127.0.0.1", 0)
client = tcp.socket.new("127.0.0.1", server.local_address.port)
peer = server.accept

client.puts "hello"
peer.gets # => "hello\n"

client.close
peer.close
server.close
```

### Middleware Stacking

Middleware wraps providers to add behavior. Stack multiple middleware for combined effects:

```crystal
require "vsock"

# Stack: Logging -> Filtering -> Memory
provider = VSock::TCP::Providers::Logging.new(
  VSock::TCP::Providers::Filtering.new(
    VSock::TCP::Providers::Memory.new
  )
)

# Configure the filtering middleware
provider.inner.block_host("malicious.com")
provider.inner.block_port(25)

tcp = VSock::TCP::Network.new(provider)
```

#### Filtering (Sandboxing)

```crystal
require "vsock"

provider = VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::System.new)
provider.block_host("malicious.com")
provider.block_port(25)  # Block SMTP
provider.allow_only_hosts("api.example.com", "cdn.example.com")  # Allowlist mode

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("api.example.com", 443)  # Allowed
# tcp.socket.new("malicious.com", 80)   # Raises VSock::Middleware::ConnectionDenied
```

#### Logging (Observability)

```crystal
require "vsock"

provider = VSock::TCP::Providers::Logging.new(VSock::TCP::Providers::System.new)
provider.log_io = STDERR
provider.log_prefix = "[TCP]"

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("example.com", 443)
# Logs: [TCP] TCP CONNECT 93.184.216.34:443
# Logs: [TCP] TCP CONNECTED
```

#### Latency (Simulation)

```crystal
require "vsock"

provider = VSock::TCP::Providers::Latency.new(VSock::TCP::Providers::Memory.new)
provider.connect_delay = 100.milliseconds
provider.resolve_delay = 50.milliseconds

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("example.com", 80)  # Delayed by 150ms total
```

#### Custom DNS Resolver

```crystal
require "vsock"

provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::System.new)
provider.map_host("api.internal", "10.0.0.1")
provider.map_host("db.internal", "10.0.0.2")

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("api.internal", 443)  # Connects to 10.0.0.1:443
```

## Categories

### TCP

```crystal
# Factory methods
tcp = VSock::TCP.system   # Real sockets
tcp = VSock::TCP.memory   # In-memory virtual network
tcp = VSock::TCP.memory(gateway)  # Shared gateway

# Socket operations
socket = tcp.socket.new("host", port)
socket = tcp.socket.new(Socket::Family::INET)
tcp.socket.open("host", port) { |s| ... }

# Server operations
server = tcp.server.new("host", port)
server = tcp.server.new(port)
tcp.server.open(port) { |s| ... }
```

### UDP

```crystal
# Factory methods
udp = VSock::UDP.system
udp = VSock::UDP.memory
udp = VSock::UDP.memory(gateway)

# Socket operations
socket = udp.socket.new
socket.bind("0.0.0.0", 5000)
socket.send("data", to: addr)
data, sender = socket.receive
```

### Unix

```crystal
# Factory methods
unix = VSock::Unix.system
unix = VSock::Unix.memory
unix = VSock::Unix.memory(gateway)

# Socket operations
socket = unix.socket.new("/tmp/app.sock")
unix.socket.open("/tmp/app.sock") { |s| ... }
sock1, sock2 = unix.socket.pair

# Server operations
server = unix.server.new("/tmp/app.sock")
unix.server.open("/tmp/app.sock") { |s| ... }
```

## Providers

### System Provider

Uses Crystal's built-in socket types and real OS networking:
- `VSock::TCP::Providers::System`
- `VSock::UDP::Providers::System`
- `VSock::Unix::Providers::System`

### Memory Provider

Simulates networking entirely in-process:
- TCP connections use cross-connected in-memory buffers
- UDP datagrams are routed through an internal gateway
- Unix sockets use virtual paths (no filesystem access)
- DNS resolution is deterministic

Ideal for tests, fuzzing, and running untrusted code without real network access.

### Middleware Providers

Each category has its own middleware implementations:
- `Filtering` - Block hosts, ports, or paths
- `Logging` - Log all operations
- `Latency` - Simulate network delays
- `CustomResolver` - Override DNS resolution (TCP/UDP only)

## Legacy API (Deprecated)

The unified provider API is still available but deprecated:

```crystal
# Deprecated - use category-based API instead
provider = VSock.system
socket = provider.tcp_connect("example.com", 80)
```

## Development

### Running Tests

```bash
shards install
crystal spec
```

### Formatting & Linting

```bash
crystal tool format
ameba
```

### Benchmarks

See `benchmark/README.md`.

## Contributing

1. Fork it
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## License

MIT
