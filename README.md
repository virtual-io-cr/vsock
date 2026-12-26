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

  # Configure class-level defaults (defaults to system if not set)
  self.tcp = VSock::TCP.memory

  def run
    # TCPSocket and TCPServer here use the configured provider
    server = TCPServer.new("127.0.0.1", 0)
    client = TCPSocket.new("127.0.0.1", server.local_address.port)

    peer = server.accept
    client.puts "hello"
    peer.gets # => "hello"

    client.close
    peer.close
    server.close
  end
end
```

#### Fiber-Local Scoping (`with_tcp` / `with_udp` / `with_unix`)

Override providers strictly for the current fiber without racing against other fibers (ideal for parallel tests or per-request sandboxing):

```crystal
require "vsock"

class Worker
  include VSock::Context

  def ping(port : Int32) : String?
    TCPSocket.open("127.0.0.1", port) do |sock|
      sock.puts "ping"
      sock.gets
    end
  end
end

gateway = VSock::Memory::Gateway.new

Worker.with_tcp(VSock::TCP.memory(gateway)) do
  Worker.with_udp(VSock::UDP.memory(gateway)) do
    Worker.with_unix(VSock::Unix.memory(gateway)) do
      # Only this fiber sees the in-memory TCP, UDP, and Unix networks
      server = Worker::TCPServer.new("127.0.0.1", 0)
      spawn do
        server.accept do |peer|
          peer.gets
          peer.puts "pong"
        end
      end

      Worker.new.ping(server.local_address.port) # => "pong"
      server.close
    end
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
peer.gets # => "hello"

client.close
peer.close
server.close
```

### Middleware Stacking

Middleware wraps providers to add behavior. Configure inner middleware via its block initializer (or a local variable) before wrapping it in outer layers:

```crystal
require "vsock"

# Stack: Logging -> Filtering -> Memory
provider = VSock::TCP::Providers::Logging.new(
  VSock::TCP::Providers::Filtering.new(
    VSock::TCP::Providers::Memory.new
  ) do |filter|
    filter.block_host("malicious.com")
    filter.block_port(25)
  end,
  log_io: STDERR,
  log_prefix: "[TCP]",
)

tcp = VSock::TCP::Network.new(provider)
```

#### Filtering (Sandboxing, CIDR & SSRF Protection)

```crystal
require "vsock"

# Block private/loopback/link-local/reserved IPv4 & IPv6 (including ::ffff:0:0/96)
# plus explicit hostnames, CIDR ranges, and ports
provider = VSock::TCP::Providers::Filtering.new(VSock::TCP::Providers::System.new) do |f|
  f.block_private_networks!
  f.block_host("malicious.com")
  f.block_host("198.51.100.0/24")
  f.block_port(25) # Block SMTP
  f.allow_only_hosts("api.example.com", "203.0.113.0/24")
end

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("api.example.com", 443) # Allowed (unless it resolves to a blocked CIDR)
# tcp.socket.new("127.0.0.1", 80)      # Raises VSock::Middleware::ConnectionDenied
# tcp.socket.new("malicious.com", 80)  # Raises VSock::Middleware::ConnectionDenied
```

Rules made of addresses do not stop a name from being looked up, and a DNS query can carry data out. Add `f.block_unlisted_names!` to refuse every name that `allow_only_hosts` does not list before anything is sent.

The addresses of a name that `allow_only_hosts` lists can be used for an hour after it was looked up, and then again after the next lookup. `f.resolved_address_lifetime(5.minutes)` changes that.

`block_private_networks!` covers the IANA special-purpose address registries: private, shared (CGNAT), loopback, link-local, benchmarking, documentation, multicast and reserved ranges, and IPv6 ranges that carry IPv4 addresses (NAT64, 6to4, Teredo, IPv4-compatible). Two consequences:

- On an IPv6-only network with NAT64 and DNS64, hosts without an IPv6 address of their own are blocked.
- The memory provider resolves unknown names to `192.0.2.1`, a documentation address, which is blocked. Map the names in question with `CustomResolver` in tests.

#### Unix Socket Path Filtering

```crystal
require "vsock"

# Exact path allowlist
exact_filter = VSock::Unix::Providers::Filtering.new(VSock::Unix::Providers::Memory.new) do |f|
  f.allow_only_paths("/tmp/app.sock", "/var/run/metrics.sock")
end

# Directory prefix allowlist (canonicalizes paths and resolves symlinks)
prefix_filter = VSock::Unix::Providers::Filtering.new(VSock::Unix::Providers::Memory.new) do |f|
  f.allow_only_path_prefixes("/tmp/sandbox-sockets")
  f.block_path("/tmp/sandbox-sockets/admin.sock")
end

unix = VSock::Unix::Network.new(prefix_filter)
server = unix.server.new("/tmp/sandbox-sockets/worker.sock") # Allowed
server.close
# unix.server.new("/tmp/sandbox-sockets/admin.sock")         # Raises VSock::Middleware::ConnectionDenied
# unix.server.new("/var/run/docker.sock")                    # Raises VSock::Middleware::ConnectionDenied
```

#### Logging (Observability)

```crystal
require "vsock"

provider = VSock::TCP::Providers::Logging.new(
  VSock::TCP::Providers::System.new,
  log_io: STDERR,
  log_prefix: "[TCP]",
)

tcp = VSock::TCP::Network.new(provider)
socket = tcp.socket.new("example.com", 443)
socket.close
# Logs:
# [TCP] RESOLVE example.com -> 93.184.216.34:0
# [TCP] CONNECT 93.184.216.34:443
# [TCP] CONNECTED to 93.184.216.34:443
```

#### Latency (Simulation)

```crystal
require "vsock"

provider = VSock::TCP::Providers::Latency.new(
  VSock::TCP::Providers::Memory.new,
  connect_delay: 100.milliseconds,
  resolve_delay: 50.milliseconds,
)

tcp = VSock::TCP::Network.new(provider)
server = tcp.server.new("127.0.0.1", 0)

# Delayed by ~150ms total (50ms resolve of "localhost" + 100ms connect)
client = tcp.socket.new("localhost", server.local_address.port)
peer = server.accept

client.close
peer.close
server.close
```

#### Custom DNS Resolver

```crystal
require "vsock"

provider = VSock::TCP::Providers::CustomResolver.new(VSock::TCP::Providers::System.new) do |r|
  r.map_host("api.internal", "10.0.0.1")
  r.map_host("db.internal", "10.0.0.2")
end

tcp = VSock::TCP::Network.new(provider)
tcp.socket.new("api.internal", 443) # Connects to 10.0.0.1:443
```

## Categories

### TCP

```crystal
# Factory methods
tcp = VSock::TCP.system          # Real sockets
tcp = VSock::TCP.memory          # In-memory virtual network
tcp = VSock::TCP.memory(gateway) # Shared gateway

# Socket operations
socket = tcp.socket.new("host", port)
socket = tcp.socket.new(Socket::Family::INET)
tcp.socket.open("host", port) { |s| ... }

# Connect from a chosen local address (port 0 picks a free port)
socket = tcp.socket.new
socket.bind(Socket::IPAddress.new("192.168.1.5", 0))
socket.local_address.port # => 52114
socket.connect(Socket::IPAddress.new("192.168.1.9", 80))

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

TCP servers set `SO_REUSEADDR`, so a restarted server gets its port back while old connections linger. Two live servers share an address and port only if both ask for it with `reuse_port: true`. As usual on macOS and BSD, one server may still take a wildcard address and another a specific one with the same port.

### Memory Provider

Simulates networking entirely in-process:
- TCP connections use cross-connected in-memory ring buffers (`SharedBuffer` / `LinkedSocket`)
- UDP datagrams are routed through an internal `VSock::Memory::Gateway`
- Unix sockets use virtual paths (no filesystem access)
- DNS resolution is deterministic (`localhost` -> `127.0.0.1`, other hostnames -> `192.0.2.1`)

Ideal for tests, fuzzing, and running untrusted code without real network access.

### Middleware Providers

Each category provides composable middleware:
- `Filtering` - Block or allowlist hostnames, IPs, CIDR ranges, ports, private networks, or Unix paths
- `Logging` - Log network operations to any `IO`
- `Latency` - Simulate resolve/connect/accept/operation delays
- `CustomResolver` - Override DNS resolution (TCP/UDP only)

A middleware of your own, derived from `VSock::TCP::Providers::DelegatingProvider`, sees unbound connections in `#connect`. Those of sockets with a local address (`Socket#bind`) raise `NotImplementedError` until it overrides `#bind_client` and `#connect_client` too, so that they cannot get past it.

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

See [benchmark/README.md](benchmark/README.md).

## Contributing

1. Fork it (<https://github.com/virtual-io-cr/vsock/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## License

MIT
