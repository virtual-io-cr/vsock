require "../../middleware/logging"

module VSock::TCP::Providers
  # Logging middleware for TCP connections.
  #
  # Emits structured log lines for `RESOLVE`, `CONNECT`/`CONNECTED`,
  # `BIND`/`BOUND`, and `ACCEPT`/`ACCEPTED` operations.
  #
  # ```
  # provider = VSock::TCP::Providers::Logging.new(
  #   VSock::TCP::Providers::Memory.new,
  #   log_io: STDERR,
  #   log_prefix: "[TCP]",
  # )
  # tcp = VSock::TCP::Network.new(provider)
  # ```
  class Logging < DelegatingProvider
    include Middleware::LoggingCore

    # Wraps `inner` and logs TCP provider operations to `log_io` with `log_prefix`.
    def initialize(inner : Provider, @log_io : IO = STDOUT, @log_prefix : String = "[VSock::TCP]")
      super(inner)
    end

    def connect(addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      log_connect(addr) { super }
    end

    def bind_client(local_address : ::Socket::IPAddress) : IO
      log "BIND CLIENT #{local_address}"
      @inner.bind_client(local_address)
    rescue ex
      log "BIND CLIENT FAILED #{local_address}: #{ex.message}"
      raise ex
    end

    def connect_client(client : IO, addr : ::Socket::IPAddress, timeout : Time::Span?) : IO
      log_connect(addr) { @inner.connect_client(client, addr, timeout) }
    end

    def bind(addr : ::Socket::IPAddress, backlog : Int32, reuse_port : Bool) : IO
      log "BIND #{addr} (backlog=#{backlog}, reuse_port=#{reuse_port})"
      io = super
      log "BOUND to #{addr}"
      io
    rescue ex
      log "BIND FAILED #{addr}: #{ex.message}"
      raise ex
    end

    def accept(listener : IO) : IO
      log "ACCEPT waiting..."
      io = super
      log "ACCEPTED connection"
      io
    rescue ex
      log "ACCEPT FAILED: #{ex.message}"
      raise ex
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      result = super
      log "RESOLVE #{hostname} -> #{result.map(&.to_s).join(", ")}"
      result
    end

    private def log_connect(addr : ::Socket::IPAddress, & : -> IO) : IO
      log "CONNECT #{addr}"
      io = yield
      log "CONNECTED to #{addr}"
      io
    rescue ex
      log "CONNECT FAILED #{addr}: #{ex.message}"
      raise ex
    end
  end
end
