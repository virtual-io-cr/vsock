# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Development Commands

```bash
# Install dependencies
shards install

# Run tests
crystal spec

# Run a single spec file
crystal spec spec/providers/memory_spec.cr

# Format code
crystal tool format

# Check formatting without modifying
crystal tool format --check

# Run linter
ameba

# Run all checks (format, lint, test)
make check

# Run benchmarks
crystal run --release benchmark/benchmark.cr
```

## Architecture

VSock is a virtual socket abstraction layer (similar to VFS for filesystems). It provides a pluggable provider system that allows swapping socket implementations without changing application code.

### Core Components

- **`Provider`** (`src/vsock/provider.cr`): Abstract base class defining the socket API. All providers implement: `tcp_socket`, `tcp_connect`, `tcp_listen`, `udp_socket`, `resolve`

- **`Wrapper`** (`src/vsock/providers/wrapper.cr`): Abstract base for composable providers that wrap other providers. Wrappers resolve through the chain (e.g., CustomResolver affects subsequent operations)

### Providers

Two core providers (`VSock.system` and `VSock.memory`) plus composable wrappers:

- **System** (`providers/system.cr`): Uses real Crystal sockets and OS DNS
- **Memory** (`providers/memory.cr`): In-memory virtual network with `Gateway` for routing, `LinkedSocket` pairs for TCP, `VirtualUDPSocket` for UDP datagrams

**Wrappers** (stack on any provider):
- **Filtering**: Block hosts/ports for sandboxing
- **Logging**: Log socket operations
- **Latency**: Simulate network delays
- **CustomResolver**: Override DNS resolution

### Socket Types

Custom socket types (`src/vsock/`) wrap underlying IO to provide consistent interfaces across providers:
- `TCPSocket`, `TCPServer`, `UDPSocket` - Accept callbacks from providers rather than raw sockets
- `Address` - Unified address representation with `Family` (IPv4/IPv6)

### Memory Provider Internals

The memory provider simulates networking entirely in-process:
- `SharedBuffer`: Cross-connected buffers with blocking reads via channels
- `LinkedSocket`: Paired sockets (client/server) sharing buffers
- `VirtualListener`: Accept queue for pending connections
- `Gateway`: Central routing table for TCP listeners and UDP sockets
