class Marzi::Capabilities::BalancesController < Api::V1::BalancesController
  include Marzi::CapabilityEndpoint

  marzi_capability "balances.list"
end
