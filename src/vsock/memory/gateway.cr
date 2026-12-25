require "sync/rw_lock"
require "./linked_socket"
require "./virtual_tcp_client"

# In-memory virtual networking primitives (`Gateway`, `LinkedSocket`, and `SharedBuffer`)
# powering `VSock::TCP::Providers::Memory`, `VSock::UDP::Providers::Memory`, and
# `VSock::Unix::Providers::Memory`.
module VSock::Memory
  # Central in-memory virtual network router shared across `Memory` providers.
  #
  # Manages virtual TCP listeners, UDP sockets, Unix listeners, deterministic
  # DNS resolution, and ephemeral port allocation without touching the OS
  # network stack or filesystem.
  #
  # ```
  # gateway = VSock::Memory::Gateway.new
  # tcp = VSock::TCP.memory(gateway)
  # udp = VSock::UDP.memory(gateway)
  # unix = VSock::Unix.memory(gateway)
  # ```
  class Gateway
    # Default maximum number of concurrent TCP listeners, UDP sockets, or Unix listeners.
    DEFAULT_MAX_LISTENERS = 1024

    # :nodoc:
    EPHEMERAL_PORT_MIN = 49152

    # :nodoc:
    EPHEMERAL_PORT_MAX = 65535

    # :nodoc:
    struct AddrKey
      getter address : String
      getter port : Int32

      def initialize(@address : String, @port : Int32)
      end

      def_equals_and_hash @address, @port
    end

    # :nodoc:
    class VirtualTCPListener < IO
      @address : ::Socket::IPAddress
      @pending : Channel(LinkedSocket)
      @gateway : Gateway
      @closed = Atomic(Bool).new(false)

      def initialize(@address : ::Socket::IPAddress, @gateway : Gateway, backlog : Int32 = 128)
        @pending = Channel(LinkedSocket).new(Math.max(backlog, 1))
      end

      getter address : ::Socket::IPAddress

      def push_connection(server_socket : LinkedSocket, timeout : Time::Span? = nil) : Nil
        raise IO::Error.new("Listener closed") if @closed.get(:acquire)
        if timeout
          select
          when @pending.send(server_socket)
          when timeout(timeout)
            raise IO::TimeoutError.new("Connection timed out")
          end
        else
          @pending.send(server_socket)
        end
      rescue Channel::ClosedError
        raise IO::Error.new("Listener closed")
      end

      def accept : LinkedSocket
        raise IO::Error.new("Listener closed") if @closed.get(:acquire)
        @pending.receive
      rescue Channel::ClosedError
        raise IO::Error.new("Listener closed")
      end

      def accept? : LinkedSocket?
        return if @closed.get(:acquire)
        select
        when sock = @pending.receive?
          sock
        else
          nil
        end
      end

      def read(slice : Bytes) : Int32
        raise NotImplementedError.new("VirtualTCPListener does not support read")
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("VirtualTCPListener does not support write")
      end

      def close : Nil
        return if @closed.swap(true, :acquire_release)
        @gateway.unbind_tcp(@address, self)
        @pending.close
        # Drain and close any queued unaccepted connections
        while sock = @pending.receive?
          sock.close
        end
      end

      def closed? : Bool
        @closed.get(:acquire)
      end
    end

    # UDP datagram with sender address
    private struct UDPDatagram
      getter data : Bytes
      getter sender : ::Socket::IPAddress

      def initialize(@data : Bytes, @sender : ::Socket::IPAddress)
      end
    end

    # :nodoc:
    class VirtualUDPSocket < IO
      MAX_DATAGRAM_SIZE = 65_507

      @local_addr : ::Socket::IPAddress
      @inbox : Channel(UDPDatagram)
      @gateway : Gateway
      @closed = Atomic(Bool).new(false)
      property read_timeout : Time::Span? = nil

      def initialize(@local_addr : ::Socket::IPAddress, @gateway : Gateway, buffer_size : Int32 = 128)
        @inbox = Channel(UDPDatagram).new(Math.max(buffer_size, 1))
      end

      getter local_addr : ::Socket::IPAddress

      def deliver(datagram : UDPDatagram) : Nil
        return if @closed.get(:acquire)
        select
        when @inbox.send(datagram)
        else
          # Drop datagram when inbox is full (standard non-blocking UDP semantics)
        end
      rescue Channel::ClosedError
      end

      def send_to(data : Bytes, dest : ::Socket::IPAddress) : Int32
        raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
        if data.size > MAX_DATAGRAM_SIZE
          raise IO::Error.new("Message too long (#{data.size} > #{MAX_DATAGRAM_SIZE})")
        end
        @gateway.route_udp(data, from: @local_addr, to: dest)
        data.size
      end

      def receive_from(buffer : Bytes) : {Int32, ::Socket::IPAddress}
        raise IO::Error.new("Socket is closed") if @closed.get(:acquire)
        datagram = if rt = @read_timeout
                     select
                     when d = @inbox.receive?
                       d || raise IO::Error.new("Socket is closed")
                     when timeout(rt)
                       raise IO::TimeoutError.new("Read timed out")
                     end
                   else
                     @inbox.receive? || raise IO::Error.new("Socket is closed")
                   end

        bytes_to_copy = Math.min(buffer.size, datagram.data.size)
        datagram.data[0, bytes_to_copy].copy_to(buffer)
        {bytes_to_copy, datagram.sender}
      rescue Channel::ClosedError
        raise IO::Error.new("Socket is closed")
      end

      def read(slice : Bytes) : Int32
        bytes, _ = receive_from(slice)
        bytes
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("Use send_to for UDP")
      end

      def close : Nil
        return if @closed.swap(true, :acquire_release)
        @gateway.unbind_udp(@local_addr, self)
        @inbox.close
      end

      def closed? : Bool
        @closed.get(:acquire)
      end

      def flush : Nil
        # No-op
      end
    end

    # :nodoc:
    class VirtualUnixListener < IO
      @path : String
      @pending : Channel(LinkedSocket)
      @gateway : Gateway
      @closed = Atomic(Bool).new(false)

      def initialize(@path : String, @gateway : Gateway, backlog : Int32 = 128)
        @pending = Channel(LinkedSocket).new(Math.max(backlog, 1))
      end

      getter path : String

      def push_connection(server_socket : LinkedSocket) : Nil
        raise IO::Error.new("Listener closed") if @closed.get(:acquire)
        @pending.send(server_socket)
      rescue Channel::ClosedError
        raise IO::Error.new("Listener closed")
      end

      def accept : LinkedSocket
        raise IO::Error.new("Listener closed") if @closed.get(:acquire)
        @pending.receive
      rescue Channel::ClosedError
        raise IO::Error.new("Listener closed")
      end

      def accept? : LinkedSocket?
        return if @closed.get(:acquire)
        select
        when sock = @pending.receive?
          sock
        else
          nil
        end
      end

      def read(slice : Bytes) : Int32
        raise NotImplementedError.new("VirtualUnixListener does not support read")
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("VirtualUnixListener does not support write")
      end

      def close : Nil
        return if @closed.swap(true, :acquire_release)
        @gateway.unbind_unix(@path, self)
        @pending.close
        # Drain and close any queued unaccepted connections
        while sock = @pending.receive?
          sock.close
        end
      end

      def closed? : Bool
        @closed.get(:acquire)
      end
    end

    # Maximum concurrent virtual TCP listeners permitted by this gateway.
    property max_tcp_listeners : Int32

    # Maximum concurrent virtual UDP sockets permitted by this gateway.
    property max_udp_sockets : Int32

    # Maximum concurrent virtual Unix listeners permitted by this gateway.
    property max_unix_listeners : Int32

    @tcp_listeners = {} of AddrKey => VirtualTCPListener
    @tcp_clients = Set(AddrKey).new
    @udp_sockets = {} of AddrKey => VirtualUDPSocket
    @unix_listeners = {} of String => VirtualUnixListener
    @tcp_lock = Sync::RWLock.new
    @udp_lock = Sync::RWLock.new
    @unix_lock = Sync::RWLock.new
    @ephemeral_port = Atomic(Int32).new(EPHEMERAL_PORT_MIN)

    # Creates a new isolated virtual network gateway with configurable listener limits.
    def initialize(
      @max_tcp_listeners : Int32 = DEFAULT_MAX_LISTENERS,
      @max_udp_sockets : Int32 = DEFAULT_MAX_LISTENERS,
      @max_unix_listeners : Int32 = DEFAULT_MAX_LISTENERS,
    )
    end

    # Deterministically resolves `hostname` on the virtual network:
    # - IP literals are returned as-is
    # - `"localhost"` resolves to `127.0.0.1`
    # - Any other hostname resolves to `192.0.2.1` (RFC 5737 TEST-NET-1)
    def resolve(hostname : String) : Array(::Socket::IPAddress)
      # If it's already an IP address, return it as-is
      if ::Socket::IPAddress.valid?(hostname)
        return [::Socket::IPAddress.new(hostname, 0)]
      end

      case hostname.downcase.rstrip('.')
      when "localhost"
        [::Socket::IPAddress.new("127.0.0.1", 0)]
      else
        # Return a mock IP for any hostname (TEST-NET-1 per RFC 5737)
        [::Socket::IPAddress.new("192.0.2.1", 0)]
      end
    end

    # Lock-free ephemeral port cursor
    def allocate_ephemeral_port : Int32
      loop do
        current = @ephemeral_port.get(:relaxed)
        next_port = current >= EPHEMERAL_PORT_MAX ? EPHEMERAL_PORT_MIN : current + 1
        return current if @ephemeral_port.compare_and_set(current, next_port)[1]
      end
    end

    # --- TCP Operations ---

    # Binds a virtual TCP listener on `address` (allocating an ephemeral port when
    # `address.port == 0`) with the given connection queue `backlog`.
    def bind_tcp(address : ::Socket::IPAddress, backlog : Int32 = 128) : VirtualTCPListener
      @tcp_lock.write do
        if @tcp_listeners.size >= @max_tcp_listeners
          raise IO::Error.new("Maximum TCP listeners exceeded (#{@max_tcp_listeners})")
        end

        bound_addr = if address.port == 0
                       port = find_free_tcp_port_unlocked
                       ::Socket::IPAddress.new(address.address, port)
                     else
                       address
                     end

        key = AddrKey.new(bound_addr.address, bound_addr.port)
        if @tcp_listeners.has_key?(key) || tcp_client_conflict_unlocked?(bound_addr)
          raise IO::Error.new("Address already in use: #{bound_addr}")
        end

        listener = VirtualTCPListener.new(bound_addr, self, backlog)
        @tcp_listeners[key] = listener
        listener
      end
    end

    # Unregisters the virtual TCP listener bound at `address`.
    # If `listener` is provided, only removes the entry if it matches that listener.
    def unbind_tcp(address : ::Socket::IPAddress, listener : VirtualTCPListener? = nil) : Nil
      key = AddrKey.new(address.address, address.port)
      @tcp_lock.write do
        if listener.nil? || @tcp_listeners[key]? == listener
          @tcp_listeners.delete(key)
        end
      end
    end

    # :nodoc:
    # Reserves `address` for a client (choosing a port when `address.port == 0`).
    def bind_tcp_client(address : ::Socket::IPAddress) : VirtualTCPClient
      @tcp_lock.write do
        address = ::Socket::IPAddress.new(address.address, find_free_tcp_port_unlocked) if address.port == 0
        listening = @tcp_listeners.each_key.any? { |key| overlap?(key, address) }
        if listening || tcp_client_conflict_unlocked?(address)
          raise IO::Error.new("Address already in use: #{address}")
        end
        @tcp_clients << AddrKey.new(address.address, address.port)
      end
      VirtualTCPClient.new(address, self)
    end

    # :nodoc:
    def unbind_tcp_client(address : ::Socket::IPAddress) : Nil
      @tcp_lock.write { @tcp_clients.delete(AddrKey.new(address.address, address.port)) }
    end

    private def tcp_client_conflict_unlocked?(address : ::Socket::IPAddress) : Bool
      @tcp_clients.any? { |key| overlap?(key, address) }
    end

    # Whether both take the same port of an address. A wildcard has them all.
    private def overlap?(key : AddrKey, address : ::Socket::IPAddress) : Bool
      return false unless key.port == address.port
      key.address == address.address || {key.address, address.address}.any?(&.in?("0.0.0.0", "::"))
    end

    # Connects to a virtual TCP listener bound at `target` (or matching wildcard
    # `0.0.0.0` / `::`) and returns the `{client_socket, server_socket}` pair.
    def connect_tcp(
      target : ::Socket::IPAddress,
      timeout : Time::Span? = nil,
      client_addr : ::Socket::IPAddress? = nil,
    ) : {LinkedSocket, LinkedSocket}
      listener = find_tcp_listener(target)
      raise IO::Error.new("Connection refused: #{target}") unless listener

      client_socket, server_socket = LinkedSocket.create_pair
      local_ip = target.family == ::Socket::Family::INET6 ? "::1" : "127.0.0.1"
      resolved_client_addr = client_addr || ::Socket::IPAddress.new(local_ip, allocate_ephemeral_port)

      client_socket.local_addr = resolved_client_addr
      client_socket.remote_addr = target
      server_socket.local_addr = listener.address
      server_socket.remote_addr = resolved_client_addr

      begin
        listener.push_connection(server_socket, timeout: timeout)
      rescue ex
        client_socket.close
        server_socket.close
        raise ex
      end

      {client_socket, server_socket}
    end

    private def find_tcp_listener(address : ::Socket::IPAddress) : VirtualTCPListener?
      @tcp_lock.read do
        # Try exact match
        if listener = @tcp_listeners[AddrKey.new(address.address, address.port)]?
          return listener
        end

        # Try IPv4 wildcard
        if listener = @tcp_listeners[AddrKey.new("0.0.0.0", address.port)]?
          return listener
        end

        # Try IPv6 wildcard
        @tcp_listeners[AddrKey.new("::", address.port)]?
      end
    end

    private def find_free_tcp_port_unlocked : Int32
      attempts = EPHEMERAL_PORT_MAX - EPHEMERAL_PORT_MIN + 1
      attempts.times do
        port = allocate_ephemeral_port
        taken = @tcp_listeners.each_key.any?(&.port.== port) || @tcp_clients.any?(&.port.== port)
        return port unless taken
      end
      raise IO::Error.new("No free ephemeral ports")
    end

    # --- UDP Operations ---

    # Binds a virtual UDP socket on `address` (allocating an ephemeral port when
    # `address.port == 0`) with the given datagram inbox `buffer_size`.
    def bind_udp(address : ::Socket::IPAddress, buffer_size : Int32 = 128) : VirtualUDPSocket
      @udp_lock.write do
        if @udp_sockets.size >= @max_udp_sockets
          raise IO::Error.new("Maximum UDP sockets exceeded (#{@max_udp_sockets})")
        end

        bound_addr = if address.port == 0
                       port = find_free_udp_port_unlocked
                       ::Socket::IPAddress.new(address.address, port)
                     else
                       address
                     end

        key = AddrKey.new(bound_addr.address, bound_addr.port)
        if @udp_sockets.has_key?(key)
          raise IO::Error.new("Address already in use: #{bound_addr}")
        end

        socket = VirtualUDPSocket.new(bound_addr, self, buffer_size)
        @udp_sockets[key] = socket
        socket
      end
    end

    # Unregisters the virtual UDP socket bound at `address`.
    # If `socket` is provided, only removes the entry if it matches that socket.
    def unbind_udp(address : ::Socket::IPAddress, socket : VirtualUDPSocket? = nil) : Nil
      key = AddrKey.new(address.address, address.port)
      @udp_lock.write do
        if socket.nil? || @udp_sockets[key]? == socket
          @udp_sockets.delete(key)
        end
      end
    end

    # Routes a UDP datagram `data` from `from` to the virtual socket bound at `to`.
    # Returns `true` if a destination socket was found, or `false` if silently dropped.
    def route_udp(data : Bytes, from : ::Socket::IPAddress, to : ::Socket::IPAddress) : Bool
      if socket = find_udp_socket(to)
        datagram = UDPDatagram.new(data.dup, from)
        socket.deliver(datagram)
        true
      else
        false # Silently dropped (normal for UDP)
      end
    end

    private def find_udp_socket(address : ::Socket::IPAddress) : VirtualUDPSocket?
      @udp_lock.read do
        # Try exact match
        if socket = @udp_sockets[AddrKey.new(address.address, address.port)]?
          return socket
        end

        # Try IPv4 wildcard
        if socket = @udp_sockets[AddrKey.new("0.0.0.0", address.port)]?
          return socket
        end

        # Try IPv6 wildcard
        @udp_sockets[AddrKey.new("::", address.port)]?
      end
    end

    private def find_free_udp_port_unlocked : Int32
      attempts = EPHEMERAL_PORT_MAX - EPHEMERAL_PORT_MIN + 1
      attempts.times do
        port = allocate_ephemeral_port
        taken = @udp_sockets.each_key.any? { |k| k.port == port }
        return port unless taken
      end
      raise IO::Error.new("No free ephemeral ports")
    end

    # --- Unix Operations ---

    # Binds a virtual Unix domain listener at `path` with the given `backlog`.
    def bind_unix(path : String, backlog : Int32 = 128) : VirtualUnixListener
      @unix_lock.write do
        if @unix_listeners.size >= @max_unix_listeners
          raise IO::Error.new("Maximum Unix listeners exceeded (#{@max_unix_listeners})")
        end

        if @unix_listeners.has_key?(path)
          raise IO::Error.new("Address already in use: #{path}")
        end

        listener = VirtualUnixListener.new(path, self, backlog)
        @unix_listeners[path] = listener
        listener
      end
    end

    # Unregisters the virtual Unix domain listener bound at `path`.
    # If `listener` is provided, only removes the entry if it matches that listener.
    def unbind_unix(path : String, listener : VirtualUnixListener? = nil) : Nil
      @unix_lock.write do
        if listener.nil? || @unix_listeners[path]? == listener
          @unix_listeners.delete(path)
        end
      end
    end

    # Connects to the virtual Unix domain listener at `path` and returns the
    # `{client_socket, server_socket}` pair.
    def connect_unix(path : String) : {LinkedSocket, LinkedSocket}
      listener = @unix_lock.read { @unix_listeners[path]? }
      raise IO::Error.new("Connection refused: #{path}") unless listener

      client_socket, server_socket = LinkedSocket.create_pair
      begin
        listener.push_connection(server_socket)
      rescue ex
        client_socket.close
        server_socket.close
        raise ex
      end

      {client_socket, server_socket}
    end

    # Creates an unnamed pair of cross-connected virtual Unix domain sockets.
    def create_unix_pair : {LinkedSocket, LinkedSocket}
      LinkedSocket.create_pair
    end
  end
end
