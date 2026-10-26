class Marzi::Capabilities::TransactionsController < Api::V1::TransactionsController
  include Marzi::CapabilityEndpoint

  marzi_capability "transactions.list"
end
