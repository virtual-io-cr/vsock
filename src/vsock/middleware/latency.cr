module VSock::Middleware
  # Reusable latency injection core for simulating network delays.
  # Include this module in DelegatingProvider subclasses.
  module LatencyCore
    property connect_delay : Time::Span = 0.milliseconds
    property resolve_delay : Time::Span = 0.milliseconds
    property accept_delay : Time::Span = 0.milliseconds
    property operation_delay : Time::Span = 0.milliseconds

    # Apply configured connect delay
    protected def apply_connect_delay : Nil
      sleep @connect_delay if @connect_delay > 0.milliseconds
    end

    # Apply configured resolve delay
    protected def apply_resolve_delay : Nil
      sleep @resolve_delay if @resolve_delay > 0.milliseconds
    end

    # Apply configured accept delay
    protected def apply_accept_delay : Nil
      sleep @accept_delay if @accept_delay > 0.milliseconds
    end

    # Apply configured operation delay (for send/receive operations)
    protected def apply_operation_delay : Nil
      sleep @operation_delay if @operation_delay > 0.milliseconds
    end
  end
end
