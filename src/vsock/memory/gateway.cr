require "./linked_socket"

module VSock::Memory
  # Central routing for virtual network.
  # Manages TCP listeners, UDP sockets, and Unix sockets for all Memory providers.
  class Gateway
    # TCP listener for accepting virtual connections
    class VirtualTCPListener < IO
      @address : ::Socket::IPAddress
      @pending : Channel(LinkedSocket)
      @closed = false

      def initialize(@address : ::Socket::IPAddress, backlog : Int32 = 128)
        @pending = Channel(LinkedSocket).new(backlog)
      end

      getter address : ::Socket::IPAddress

      def push_connection(server_socket : LinkedSocket) : Nil
        raise IO::Error.new("Listener closed") if @closed
        @pending.send(server_socket)
      end

      def accept : LinkedSocket
        raise IO::Error.new("Listener closed") if @closed
        @pending.receive
      end

      def read(slice : Bytes) : Int32
        raise NotImplementedError.new("VirtualTCPListener does not support read")
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("VirtualTCPListener does not support write")
      end

      def close : Nil
        @closed = true
        @pending.close
      end

      def closed? : Bool
        @closed
      end
    end

    # UDP datagram with sender address
    private struct UDPDatagram
      getter data : Bytes
      getter sender : ::Socket::IPAddress

      def initialize(@data : Bytes, @sender : ::Socket::IPAddress)
      end
    end

    # Virtual UDP socket with inbox for datagrams
    class VirtualUDPSocket < IO
      @local_addr : ::Socket::IPAddress
      @inbox : Channel(UDPDatagram)
      @gateway : Gateway
      @closed = false

      def initialize(@local_addr : ::Socket::IPAddress, @gateway : Gateway, buffer_size : Int32 = 128)
        @inbox = Channel(UDPDatagram).new(buffer_size)
      end

      getter local_addr : ::Socket::IPAddress

      def deliver(datagram : UDPDatagram) : Nil
        @inbox.send(datagram) unless @closed
      end

      def send_to(data : Bytes, dest : ::Socket::IPAddress) : Int32
        raise IO::Error.new("Socket is closed") if @closed
        @gateway.route_udp(data, from: @local_addr, to: dest)
        data.size
      end

      def receive_from(buffer : Bytes) : {Int32, ::Socket::IPAddress}
        raise IO::Error.new("Socket is closed") if @closed
        datagram = @inbox.receive
        bytes_to_copy = Math.min(buffer.size, datagram.data.size)
        datagram.data[0, bytes_to_copy].copy_to(buffer)
        {bytes_to_copy, datagram.sender}
      end

      def read(slice : Bytes) : Int32
        bytes, _ = receive_from(slice)
        bytes
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("Use send_to for UDP")
      end

      def close : Nil
        return if @closed
        @closed = true
        @inbox.close
      end

      def closed? : Bool
        @closed
      end

      def flush : Nil
        # No-op
      end
    end

    # Virtual Unix listener
    class VirtualUnixListener < IO
      @path : String
      @pending : Channel(LinkedSocket)
      @closed = false

      def initialize(@path : String, backlog : Int32 = 128)
        @pending = Channel(LinkedSocket).new(backlog)
      end

      getter path : String

      def push_connection(server_socket : LinkedSocket) : Nil
        raise IO::Error.new("Listener closed") if @closed
        @pending.send(server_socket)
      end

      def accept : LinkedSocket
        raise IO::Error.new("Listener closed") if @closed
        @pending.receive
      end

      def read(slice : Bytes) : Int32
        raise NotImplementedError.new("VirtualUnixListener does not support read")
      end

      def write(slice : Bytes) : Nil
        raise NotImplementedError.new("VirtualUnixListener does not support write")
      end

      def close : Nil
        @closed = true
        @pending.close
      end

      def closed? : Bool
        @closed
      end
    end

    @tcp_listeners = {} of String => VirtualTCPListener
    @udp_sockets = {} of String => VirtualUDPSocket
    @unix_listeners = {} of String => VirtualUnixListener
    @ephemeral_port = 49152
    @mutex = Mutex.new

    # DNS resolution for virtual network
    def resolve(hostname : String) : Array(::Socket::IPAddress)
      # If it's already an IP address, return it as-is
      if ::Socket::IPAddress.valid?(hostname)
        return [::Socket::IPAddress.new(hostname, 0)]
      end

      case hostname
      when "localhost"
        [::Socket::IPAddress.new("127.0.0.1", 0)]
      else
        # Return a mock IP for any hostname (TEST-NET-1 per RFC 5737)
        [::Socket::IPAddress.new("192.0.2.1", 0)]
      end
    end

    # Allocate an ephemeral port
    def allocate_ephemeral_port : Int32
      @mutex.synchronize do
        port = @ephemeral_port
        @ephemeral_port += 1
        @ephemeral_port = 49152 if @ephemeral_port > 65535
        port
      end
    end

    private def find_free_ephemeral_port : Int32
      @mutex.synchronize do
        start_port = @ephemeral_port

        loop do
          port = @ephemeral_port
          @ephemeral_port += 1
          @ephemeral_port = 49152 if @ephemeral_port > 65535

          key_tcp_any = "0.0.0.0:#{port}"
          key_tcp_localhost = "127.0.0.1:#{port}"
          key_tcp_ipv6_wildcard = ":::#{port}"

          key_udp_any = "0.0.0.0:#{port}"
          key_udp_localhost = "127.0.0.1:#{port}"

          tcp_taken = @tcp_listeners.has_key?(key_tcp_any) || @tcp_listeners.has_key?(key_tcp_localhost) || @tcp_listeners.has_key?(key_tcp_ipv6_wildcard)
          udp_taken = @udp_sockets.has_key?(key_udp_any) || @udp_sockets.has_key?(key_udp_localhost)

          return port unless tcp_taken || udp_taken

          break if @ephemeral_port == start_port
        end

        raise IO::Error.new("No free ephemeral ports")
      end
    end

    # --- TCP Operations ---

    def bind_tcp(address : ::Socket::IPAddress, backlog : Int32 = 128) : VirtualTCPListener
      if address.port == 0
        address = ::Socket::IPAddress.new(address.address, find_free_ephemeral_port)
      end

      key = "#{address.address}:#{address.port}"
      @mutex.synchronize do
        if @tcp_listeners.has_key?(key)
          raise IO::Error.new("Address already in use: #{key}")
        end
        listener = VirtualTCPListener.new(address, backlog)
        @tcp_listeners[key] = listener
        listener
      end
    end

    def unbind_tcp(address : ::Socket::IPAddress) : Nil
      key = "#{address.address}:#{address.port}"
      @mutex.synchronize do
        @tcp_listeners.delete(key)
      end
    end

    def connect_tcp(target : ::Socket::IPAddress) : {LinkedSocket, LinkedSocket}
      listener = find_tcp_listener(target)
      raise IO::Error.new("Connection refused: #{target}") unless listener

      client_socket, server_socket = LinkedSocket.create_pair
      listener.push_connection(server_socket)
      {client_socket, server_socket}
    end

    private def find_tcp_listener(address : ::Socket::IPAddress) : VirtualTCPListener?
      @mutex.synchronize do
        # Try exact match
        key = "#{address.address}:#{address.port}"
        return @tcp_listeners[key]? if @tcp_listeners.has_key?(key)

        # Try IPv4 wildcard
        wildcard_key = "0.0.0.0:#{address.port}"
        return @tcp_listeners[wildcard_key]? if @tcp_listeners.has_key?(wildcard_key)

        # Try IPv6 wildcard
        wildcard_key = ":::#{address.port}"
        @tcp_listeners[wildcard_key]?
      end
    end

    # --- UDP Operations ---

    def bind_udp(address : ::Socket::IPAddress) : VirtualUDPSocket
      if address.port == 0
        address = ::Socket::IPAddress.new(address.address, find_free_ephemeral_port)
      end

      key = "#{address.address}:#{address.port}"
      @mutex.synchronize do
        if @udp_sockets.has_key?(key)
          raise IO::Error.new("Address already in use: #{key}")
        end
        socket = VirtualUDPSocket.new(address, self)
        @udp_sockets[key] = socket
        socket
      end
    end

    def unbind_udp(address : ::Socket::IPAddress) : Nil
      key = "#{address.address}:#{address.port}"
      @mutex.synchronize do
        @udp_sockets.delete(key)
      end
    end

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
      @mutex.synchronize do
        # Try exact match
        key = "#{address.address}:#{address.port}"
        return @udp_sockets[key]? if @udp_sockets.has_key?(key)

        # Try wildcard
        wildcard_key = "0.0.0.0:#{address.port}"
        @udp_sockets[wildcard_key]?
      end
    end

    # --- Unix Operations ---

    def bind_unix(path : String, backlog : Int32 = 128) : VirtualUnixListener
      @mutex.synchronize do
        if @unix_listeners.has_key?(path)
          raise IO::Error.new("Address already in use: #{path}")
        end
        listener = VirtualUnixListener.new(path, backlog)
        @unix_listeners[path] = listener
        listener
      end
    end

    def unbind_unix(path : String) : Nil
      @mutex.synchronize do
        @unix_listeners.delete(path)
      end
    end

    def connect_unix(path : String) : {LinkedSocket, LinkedSocket}
      listener = @mutex.synchronize { @unix_listeners[path]? }
      raise IO::Error.new("Connection refused: #{path}") unless listener

      client_socket, server_socket = LinkedSocket.create_pair
      listener.push_connection(server_socket)
      {client_socket, server_socket}
    end

    def create_unix_pair : {LinkedSocket, LinkedSocket}
      LinkedSocket.create_pair
    end
  end
end
