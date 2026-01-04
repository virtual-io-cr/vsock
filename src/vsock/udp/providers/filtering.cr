require "../../middleware/filtering"

module VSock::UDP::Providers
  # Filtering middleware for blocking hosts/ports.
  class Filtering < DelegatingProvider
    include Middleware::FilteringRules

    def create(family : ::Socket::Family, bind_addr : ::Socket::IPAddress?) : IO
      if addr = bind_addr
        check_port!(addr.port)
      end
      super
    end

    def send(socket : IO, data : Bytes, to : ::Socket::IPAddress) : Int32
      check_host!(to.address)
      check_port!(to.port)
      super
    end
  end
end
