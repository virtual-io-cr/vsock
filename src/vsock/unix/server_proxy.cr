module VSock::Unix
  # Static API mirror for UNIXServer.
  # Composes Provider primitives into Crystal's convenience APIs.
  class ServerProxy
    @provider : Provider

    # Creates a `ServerProxy` backed by `provider`.
    def initialize(@provider : Provider)
    end

    # UNIXServer.new(path, type, backlog) - bind and listen
    def new(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128) : Server
      server = Server.new(@provider, type: type)
      server.bind(path.to_s, type, backlog)
      server
    end

    # UNIXServer.open - convenience with auto-close
    def open(path : Path | String, type : ::Socket::Type = ::Socket::Type::STREAM, backlog : Int32 = 128, & : Server ->) : Nil
      server = new(path, type, backlog)
      begin
        yield server
      ensure
        server.close
      end
    end
  end
end
