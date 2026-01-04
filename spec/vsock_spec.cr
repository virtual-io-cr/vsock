require "./spec_helper"

describe VSock do
  it "creates system networks" do
    VSock::TCP.system.should be_a(VSock::TCP::Network)
    VSock::UDP.system.should be_a(VSock::UDP::Network)
    VSock::Unix.system.should be_a(VSock::Unix::Network)
  end

  it "creates memory networks" do
    VSock::TCP.memory.should be_a(VSock::TCP::Network)
    VSock::UDP.memory.should be_a(VSock::UDP::Network)
    VSock::Unix.memory.should be_a(VSock::Unix::Network)
  end
end
