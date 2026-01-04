module VSock::Middleware
  # Reusable filtering rules for host/port/path blocking.
  # Include this module in DelegatingProvider subclasses.
  module FilteringRules
    property blocked_hosts : Set(String) = Set(String).new
    property blocked_ports : Set(Int32) = Set(Int32).new
    property blocked_paths : Set(String) = Set(String).new
    property allowed_hosts : Set(String)? = nil

    # Block connections to a specific host
    def block_host(host : String) : self
      @blocked_hosts << host
      self
    end

    # Block connections to a specific port
    def block_port(port : Int32) : self
      @blocked_ports << port
      self
    end

    # Block connections to a specific path (for Unix sockets)
    def block_path(path : String) : self
      @blocked_paths << path
      self
    end

    # Only allow connections to specified hosts (allowlist mode)
    def allow_only_hosts(*hosts : String) : self
      @allowed_hosts = hosts.to_set
      self
    end

    # Check if host is allowed, raises ConnectionDenied if blocked
    protected def check_host!(host : String) : Nil
      if allowed = @allowed_hosts
        unless allowed.includes?(host)
          raise ConnectionDenied.new("Host not in allowlist: #{host}")
        end
      end

      if @blocked_hosts.includes?(host)
        raise ConnectionDenied.new("Host blocked: #{host}")
      end
    end

    # Check if port is allowed, raises ConnectionDenied if blocked
    protected def check_port!(port : Int32) : Nil
      if @blocked_ports.includes?(port)
        raise ConnectionDenied.new("Port blocked: #{port}")
      end
    end

    # Check if path is allowed, raises ConnectionDenied if blocked
    protected def check_path!(path : String) : Nil
      if @blocked_paths.includes?(path)
        raise ConnectionDenied.new("Path blocked: #{path}")
      end
    end
  end

  # Exception raised when a connection is denied by filtering rules
  class ConnectionDenied < Exception
  end
end
