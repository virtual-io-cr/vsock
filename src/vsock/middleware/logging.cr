require "sync/rw_lock"

module VSock::Middleware
  # Reusable concurrency-safe logging core included by protocol `Logging`
  # middleware providers (`VSock::TCP::Providers::Logging`,
  # `VSock::UDP::Providers::Logging`, `VSock::Unix::Providers::Logging`).
  module LoggingCore
    # Destination `IO` where log lines are written (defaults to `STDOUT`).
    property log_io : IO = STDOUT

    # Prefix prepended to every log line (defaults to `"[VSock]"`).
    property log_prefix : String = "[VSock]"
    @log_lock = Sync::RWLock.new

    # Log a message with the configured prefix (thread/fiber safe)
    protected def log(message : String) : Nil
      @log_lock.write do
        @log_io.puts "#{@log_prefix} #{message}"
      end
    end

    # Log an operation with timing information
    protected def log_timed(operation : String, & : -> T) : T forall T
      start = Time.instant
      begin
        result = yield
        elapsed = Time.instant - start
        log "#{operation} completed in #{elapsed.total_milliseconds.round(2)}ms"
        result
      rescue ex
        elapsed = Time.instant - start
        log "#{operation} failed after #{elapsed.total_milliseconds.round(2)}ms: #{ex.message}"
        raise ex
      end
    end
  end
end
