# Serves one Api::V1 read endpoint to the signed-in browser, for one marzi widget.
#
# The host page makes these requests after darzi's runtime has accepted a call
# from the widget's frame. The checks here do not trust the page: the widget must
# belong to the signed-in user, be approved, and hold a grant for this capability,
# and only the capability's own parameters are accepted. Only GET routes exist.
#
# The API controller's own scoping and views are reused unchanged. Session
# authentication replaces the API key, and the scope is always "read".
module Marzi::CapabilityEndpoint
  extend ActiveSupport::Concern

  ROUTING_PARAMS = %w[controller action widget_id format].freeze

  included do
    class_attribute :marzi_capability_name, instance_writer: false

    skip_before_action :authenticate_request!, :check_api_key_rate_limit, :log_api_access
    # A data read must not start a family sync; the dashboard request already may.
    skip_before_action :sync_family

    # Prepended in reverse: the session is found first, then the grant is
    # checked, before any other callback sees the request.
    prepend_before_action :authorize_marzi_capability!
    prepend_before_action :authenticate_user!
  end

  class_methods do
    def marzi_capability(name)
      raise ArgumentError, "unknown marzi capability #{name}" unless Marzi::Capability.find(name)

      self.marzi_capability_name = name
    end
  end

  private
    def marzi_capability
      Marzi::Capability.find(marzi_capability_name)
    end

    def authorize_marzi_capability!
      return unless Current.user # authenticate_user! has redirected

      @authentication_method = :session
      widget = Current.user.marzi_widgets.find_by(id: params[:widget_id]) if valid_uuid?(params[:widget_id])

      if widget.nil? || widget.family_id != Current.family.id
        render_marzi_refusal(:not_found, "widget_not_found")
      elsif !widget.ready?
        render_marzi_refusal(:forbidden, "widget_not_approved")
      elsif !widget.granted?(marzi_capability.name)
        render_marzi_refusal(:forbidden, "capability_not_granted")
      elsif (unknown = unknown_marzi_params).any?
        render_marzi_refusal(:bad_request, "unknown_parameter", unknown.join(", "))
      end
    end

    # Names outside the capability's allowlist, and allowed names whose value is
    # a nested hash, which no endpoint here reads.
    def unknown_marzi_params
      given = params.keys - ROUTING_PARAMS
      given.reject { |key| marzi_capability.params.include?(key) && !params[key].is_a?(ActionController::Parameters) }
    end

    def render_marzi_refusal(status, error, detail = nil)
      render json: { error: error, capability: marzi_capability.name, detail: detail }.compact, status: status
    end

    def current_resource_owner
      Current.user
    end

    def current_scopes
      [ "read" ]
    end
end
