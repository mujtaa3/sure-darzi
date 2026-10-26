class Marzi::Capabilities::BalanceSheetController < Api::V1::BalanceSheetController
  include Marzi::CapabilityEndpoint

  marzi_capability "balanceSheet.get"
end
