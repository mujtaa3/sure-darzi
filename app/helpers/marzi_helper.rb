module MarziHelper
  def marzi_generation_available?
    Current.user&.ai_enabled? == true && Marzi::Generator.available?
  end

  # The data attributes that marzi_widget_controller.js needs to run one approved
  # widget. Only granted capabilities are listed: the browser registers nothing
  # else, and the server checks each call again.
  def marzi_widget_slot_data(widget)
    {
      controller: "marzi-widget",
      marzi_widget_id_value: widget.id,
      marzi_widget_title_value: widget.title,
      marzi_widget_html_value: widget.html,
      marzi_widget_libs_value: widget.libs,
      marzi_widget_libraries_value: marzi_library_urls,
      marzi_widget_capabilities_value: marzi_capability_specs(widget),
      marzi_widget_state_url_value: marzi_widget_state_path(widget),
      marzi_widget_font_url_value: asset_path("geist/Geist[wght].woff2"),
      marzi_widget_repair_url_value: (repair_marzi_widget_change_path(widget) if marzi_generation_available?),
      marzi_widget_messages_value: {
        never_started: t("marzi.widgets.slot.never_started"),
        script_error: t("marzi.widgets.slot.script_error"),
        host_error: t("marzi.widgets.slot.host_error"),
        repair: t("marzi.widgets.slot.repair"),
        log_host: t("marzi.widgets.log.host"),
        log_widget: t("marzi.widgets.log.widget"),
        log_refused: t("marzi.widgets.log.refused"),
        log_server_refused: t("marzi.widgets.log.server_refused")
      }
    }.compact
  end

  private
    def marzi_capability_specs(widget)
      widget.granted_capability_definitions.to_h do |capability|
        url = public_send("marzi_widget_capabilities_#{capability.key}_path", widget)
        [ capability.name, { url: url, params: capability.params, description: capability.description } ]
      end
    end

    # Libraries the host vendors for widgets, by name.
    def marzi_library_urls
      Marzi::Library.all.to_h { |library| [ library.name, asset_path(library.asset) ] }
    end
end
