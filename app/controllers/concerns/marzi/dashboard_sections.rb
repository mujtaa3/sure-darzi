# Puts the user's approved marzi widgets on the dashboard as sections, mixed
# with Sure's own. They share one saved order, and hiding, collapsing and the
# height and width presets work as they do for any other section.
module Marzi::DashboardSections
  extend ActiveSupport::Concern

  SECTION_LAYOUT = { col_span: "full", grow: true, min_height: 208, width_toggle: true }.freeze
  KEY_PREFIX = "marzi_".freeze

  included do
    before_action :set_marzi_pending_widgets, only: :dashboard
    helper_method :marzi_generation_available?
  end

  private
    # Widgets on their way to the dashboard, so a closed dialog can be reopened.
    def set_marzi_pending_widgets
      @marzi_pending_widgets = Current.user.marzi_widgets.where.not(status: :ready).ordered.to_a
    end

    def marzi_generation_available?
      Current.user.ai_enabled? && Marzi::Generator.available?
    end

    def marzi_section_builders
      marzi_dashboard_widgets.to_h do |widget|
        [ widget.section_key, -> { marzi_section(widget) } ]
      end
    end

    def marzi_section(widget)
      {
        key: widget.section_key,
        title_text: marzi_section_title(widget),
        partial: "marzi/widgets/section",
        layout: section_layout(widget.section_key),
        locals: { widget: widget },
        visible: true,
        collapsible: true,
        marzi_widget: widget
      }
    end

    # Just enough for the hidden list.
    def marzi_hidden_section(key)
      widget = marzi_dashboard_widgets.find { |w| w.section_key == key }
      { key: key, title_text: marzi_section_title(widget), visible: true } if widget
    end

    def marzi_section_title(widget)
      widget.title.presence || t("marzi.widgets.section.untitled")
    end

    def marzi_section_layout(key)
      SECTION_LAYOUT if marzi_section_key?(key)
    end

    # Only the signed-in user's own approved widgets have dashboard keys.
    def marzi_section_key?(key)
      key.to_s.start_with?(KEY_PREFIX) && marzi_dashboard_widgets.any? { |w| w.section_key == key }
    end

    def marzi_dashboard_widgets
      @marzi_dashboard_widgets ||= Current.user.marzi_widgets.ready.ordered.to_a
    end
end
