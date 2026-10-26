class Marzi::Capabilities::RecurringTransactionsController < Api::V1::RecurringTransactionsController
  include Marzi::CapabilityEndpoint

  marzi_capability "recurringTransactions.list"
end
