class Marzi::Capabilities::AccountsController < Api::V1::AccountsController
  include Marzi::CapabilityEndpoint

  marzi_capability "accounts.list"
end
