class Marzi::Capabilities::BudgetsController < Api::V1::BudgetsController
  include Marzi::CapabilityEndpoint

  marzi_capability "budgets.list"
end
