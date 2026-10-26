class Marzi::Capabilities::CashFlowsController < Api::V1::CashFlowsController
  include Marzi::CapabilityEndpoint

  marzi_capability "cashFlow.get"
end
