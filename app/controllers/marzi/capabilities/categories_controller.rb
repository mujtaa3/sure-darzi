class Marzi::Capabilities::CategoriesController < Api::V1::CategoriesController
  include Marzi::CapabilityEndpoint

  marzi_capability "categories.list"
end
