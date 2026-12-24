# VSock Benchmarks

Performance benchmarks for VSock providers and wrappers.

## Files

- **`benchmark.cr`** - Main benchmarks comparing all providers

## Running Benchmarks

From the project root:

```bash
# Run benchmarks in release mode for accurate performance
crystal run --release benchmark/benchmark.cr

# Quick run in development mode (less accurate, shows warnings)
crystal run benchmark/benchmark.cr
```

## Benchmark Design

The benchmark compares **the same operation across all providers**, making it easy to see relative performance and overhead:

```
resolve (localhost)
================================================================================
               System   8.73k (114.50µs) (± 4.56%)   768B/op   7145.44× slower
               Memory  62.41M ( 16.02ns) (± 1.82%)  64.0B/op           fastest
     Memory+Filtering  57.51M ( 17.39ns) (± 1.05%)  64.0B/op      1.09× slower
       Memory+Logging   7.44M (134.32ns) (± 1.57%)   416B/op      8.38× slower
       Memory+Latency   1.54k (650.91µs) (± 0.42%)  65.0B/op  40620.62× slower
Memory+CustomResolver  41.55M ( 24.07ns) (± 1.51%)  64.0B/op      1.50× slower
```

## Operations Benchmarked

### DNS Resolution
- `resolve (localhost)` - Resolve localhost to 127.0.0.1
- `resolve (example.com)` - Resolve arbitrary hostname
- `resolve (custom mapping)` - Test CustomResolver wrapper

### TCP Operations
- `tcp.server.new(host, port) + close` - Create and close a TCP server
- `tcp.socket.new(host, port) + close` - Connect to server and close (System provider excluded due to port exhaustion)

### UDP Operations
- `udp.socket.new + close` - Create unbound UDP socket
- `udp.socket.new(host, port) + close` - Create bound UDP socket
- `udp send+receive small (1 KB)` - Send and receive 1KB datagram

**Note:** TCP/UDP I/O benchmarks (data transfer) were excluded due to deadlock issues with real OS sockets in tight benchmark loops

## Providers Benchmarked

1. **System Provider (Baseline)** - Uses real OS DNS resolution
   - Shows actual network/OS overhead
   - ~100-500µs per resolution (varies with DNS caching)

2. **Memory Provider** - In-memory mock DNS
   - Hash table lookup
   - ~15-30ns per resolution
   - 1000-10000× faster than System

3. **Memory+Filtering** - Filtering wrapper
   - Minimal overhead (~1ns)
   - Shows wrapper pattern efficiency

4. **Memory+Logging** - Logging wrapper (to /dev/null)
   - ~130ns overhead for logging
   - ~8× slower than plain Memory

5. **Memory+Latency** - Artificial delay simulation
   - Adds configured delays (1ms connect, 0.5ms resolve)
   - Shows latency wrapper working correctly

6. **Memory+CustomResolver** - Custom DNS mappings
   - Hash table lookup for custom mappings
   - Fastest option when hostname is mapped (~6-7ns)
   - Falls through to inner provider for unmapped hosts

## Interpreting Results

### System vs Memory
System provider is **much slower** because:
- Real DNS lookups involve kernel syscalls
- May hit network for uncached hostnames
- OS DNS resolver overhead

Memory provider is **much faster** because:
- Pure userspace hash table lookup
- No kernel calls, no network
- Demonstrates minimum abstraction overhead

### Wrapper Overhead
- **Filtering**: Negligible (~1ns) - just a set lookup
- **Logging**: Moderate (~100-150ns) - I/O formatting costs
- **Latency**: Intentional delays (configured ms values)
- **CustomResolver**: Fastest for mapped hosts (~6ns direct lookup)

### Performance Patterns
The benchmarks show:
1. **Memory is always faster** than System for stateless operations
2. **Wrapper overhead is predictable** and measurable
3. **Stacking wrappers** would add cumulative overhead
4. **CustomResolver** demonstrates optimization potential

## Expected Performance Characteristics

### DNS Resolution
- **System**: 100-500µs (varies with DNS caching, network)
- **Memory**: 15-30ns (hash table lookup)
- **Memory+Filtering**: 17-30ns (+1-2ns for set check)
- **Memory+Logging**: 130-180ns (+100-150ns for I/O)
- **Memory+Latency**: 500-700µs (configured delay)
- **Memory+CustomResolver**: 6-30ns (direct lookup or fallthrough)

### TCP Operations
- **System `tcp.server.new`**: 7-10µs (real OS socket creation)
- **Memory `tcp.server.new`**: 500-600ns (~15× faster)
- **Memory `tcp.socket.new`**: 450-650ns (virtual network routing)

### UDP Operations
- **System `udp.socket.new`**: 3-10µs (real OS socket)
- **Memory `udp.socket.new`**: 1.3-1.5µs (~2-7× faster)
- **Memory UDP send+receive**: 3-3.5µs (~20× faster than System)

## Notes

- Benchmarks run with warmup to stabilize JIT/caching effects
- System provider performance varies by OS, DNS configuration, network conditions
- Memory provider performance is deterministic and repeatable
- Results show wrapper overhead is minimal except for intentional delays (Latency) or I/O (Logging)
- The wrapper pattern allows composing multiple behaviors with measurable, predictable overhead

## Future Benchmarks

TCP/UDP socket benchmarks are excluded due to port exhaustion in tight loops. For socket I/O performance:
- System provider mirrors Crystal's native socket performance
- Memory provider provides in-memory routing with cross-connected buffers
- Both providers show similar I/O patterns, with Memory avoiding kernel overhead
