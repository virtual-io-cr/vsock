require "../../middleware/logging"

module VSock::UDP::Providers
  # Logging middleware for UDP operations (`BIND`, `CREATE`, `SEND`, `RECEIVE`, `RESOLVE`).
  #
  # ```
  # provider = VSock::UDP::Providers::Logging.new(VSock::UDP::Providers::Memory.new)
  # provider.log_io = STDERR
  # provider.log_prefix = "[UDP]"
  # udp = VSock::UDP::Network.new(provider)
  # ```
  class Logging < DelegatingProvider
    include Middleware::LoggingCore

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        log "UDP BIND #{addr}"
      else
        log "UDP CREATE (ephemeral)"
      end
      io = super
      log "UDP CREATED"
      io
    rescue ex
      log "UDP CREATE FAILED: #{ex.message}"
      raise ex
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      log "UDP SEND #{data.size} bytes to #{to}"
      result = super
      log "UDP SENT #{result} bytes"
      result
    rescue ex
      log "UDP SEND FAILED: #{ex.message}"
      raise ex
    end

    def receive(socket : IO, buffer : Bytes) : {Int32, ::Socket::IPAddress}
      log "UDP RECEIVE (waiting)"
      bytes, addr = super
      log "UDP RECEIVED #{bytes} bytes from #{addr}"
      {bytes, addr}
    rescue ex
      log "UDP RECEIVE FAILED: #{ex.message}"
      raise ex
    end

    def resolve(hostname : String) : Array(::Socket::IPAddress)
      log "UDP RESOLVE #{hostname}"
      result = super
      log "UDP RESOLVED #{hostname} -> #{result.map(&.address).join(", ")}"
      result
    rescue ex
      log "UDP RESOLVE FAILED: #{ex.message}"
      raise ex
    end
  end
end
