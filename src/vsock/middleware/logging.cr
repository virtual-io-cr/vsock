require "sync/rw_lock"

module VSock::Middleware
  # Reusable logging core for network operations.
  # Include this module in DelegatingProvider subclasses.
  module LoggingCore
    property log_io : IO = STDOUT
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
