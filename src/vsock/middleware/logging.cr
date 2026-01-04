module VSock::Middleware
  # Reusable logging core for network operations.
  # Include this module in DelegatingProvider subclasses.
  module LoggingCore
    property log_io : IO = STDOUT
    property log_prefix : String = "[VSock]"

    # Log a message with the configured prefix
    protected def log(message : String) : Nil
      @log_io.puts "#{@log_prefix} #{message}"
    end

    # Log an operation with timing information
    protected def log_timed(operation : String, & : -> T) : T forall T
      start = Time.monotonic
      begin
        result = yield
        elapsed = Time.monotonic - start
        log "#{operation} completed in #{elapsed.total_milliseconds.round(2)}ms"
        result
      rescue ex
        elapsed = Time.monotonic - start
        log "#{operation} failed after #{elapsed.total_milliseconds.round(2)}ms: #{ex.message}"
        raise ex
      end
    end
  end
end
