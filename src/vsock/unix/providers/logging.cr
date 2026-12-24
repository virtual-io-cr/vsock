require "../../middleware/logging"

module VSock::Unix::Providers
  # Logging middleware for Unix domain socket operations (`CONNECT`, `PAIR`, `BIND`, `ACCEPT`).
  #
  # ```
  # provider = VSock::Unix::Providers::Logging.new(VSock::Unix::Providers::Memory.new)
  # provider.log_io = STDERR
  # provider.log_prefix = "[UNIX]"
  # unix = VSock::Unix::Network.new(provider)
  # ```
  class Logging < DelegatingProvider
    include Middleware::LoggingCore

    def connect(path : String, type : ::Socket::Type) : IO
      log "UNIX CONNECT #{path} (#{type})"
      io = super
      log "UNIX CONNECTED"
      io
    rescue ex
      log "UNIX CONNECT FAILED: #{ex.message}"
      raise ex
    end

    def pair(type : ::Socket::Type) : {IO, IO}
      log "UNIX PAIR (#{type})"
      result = super
      log "UNIX PAIR CREATED"
      result
    rescue ex
      log "UNIX PAIR FAILED: #{ex.message}"
      raise ex
    end

    def bind(path : String, type : ::Socket::Type, backlog : Int32) : IO
      log "UNIX BIND #{path} (#{type}, backlog: #{backlog})"
      io = super
      log "UNIX BOUND"
      io
    rescue ex
      log "UNIX BIND FAILED: #{ex.message}"
      raise ex
    end

    def accept(listener : IO) : IO
      log "UNIX ACCEPT (waiting)"
      io = super
      log "UNIX ACCEPTED"
      io
    rescue ex
      log "UNIX ACCEPT FAILED: #{ex.message}"
      raise ex
    end
  end
end
