# What the model is told it may call and use. The shapes come from
# docs/api/openapi.yaml; the registry decides which capabilities exist and which
# arguments they accept. None of this text enforces anything: the server checks
# every call (Marzi::CapabilityEndpoint).
#
# No household data is in it: only today's date, the currency code and the
# shape of each response.
module Marzi
  class CapabilityDocs
    OPENAPI = Rails.root.join("docs/api/openapi.yaml")
    MAX_DEPTH = 4
    DESCRIPTION_LIMIT = 240

    def initialize(family:)
      @family = family
    end

    def capabilities_text
      [ host_notes, *Capability.all.map { |capability| capability_section(capability) } ].join("\n\n")
    end

    def libraries_text
      <<~TEXT.strip
        - `theme`: always loaded; do not declare it in `<libs>`. It sets the page font and
          text colour to match the app, and defines CSS variables for everything else:
          `--sure-text`, `--sure-text-secondary`, `--sure-text-subdued` (text);
          `--sure-bg`, `--sure-bg-inset` (surfaces; the page already has `--sure-bg`);
          `--sure-border`; `--sure-success`, `--sure-destructive`, `--sure-warning`;
          `--sure-font`, `--sure-font-mono`; and `--sure-chart-1` to `--sure-chart-8` for data
          series. Canvas code cannot read CSS variables, so the same values are in
          `window.sureTheme = { mode: "light" | "dark", colors: { "--sure-text": ..., ... }, palette: [...] }`.
        #{Library.all.map { |library| library_line(library) }.join("\n")}
      TEXT
    end

    private
      attr_reader :family

      def host_notes
        <<~TEXT.strip
          Notes from the app that hosts the widget:
          - Today is #{today.iso8601}. Dates are YYYY-MM-DD. The household's currency is #{family.currency}.
          - The widget is a card on the app's dashboard, in light or dark mode. Use the `theme`
            library's CSS variables for every colour and font, so the widget matches either
            mode. This replaces the advice to assume a light background and system fonts. Do not
            set a background on `html` or `body`, and do not add a card border or shadow: the
            dashboard draws the card and its title.
          - Lists are paginated, at most 100 items a page (`per_page: 100`). Read
            `pagination.total_pages` and fetch further pages when you need all items.
          - Amounts arrive as strings. Use the decimal fields (for example `amount_decimal`) or the
            `*_cents` fields for arithmetic, and the formatted fields only for display.
        TEXT
      end

      def today
        zone = ActiveSupport::TimeZone[family.timezone.to_s] || Time.zone
        Time.current.in_time_zone(zone).to_date
      end

      def library_line(library)
        "- `#{library.name}`: #{library_notes(library)}"
      end

      def library_notes(library)
        case library.name
        when "chartjs"
          "Chart.js #{library.version}, as the global `Chart` (a UMD build: no imports and no " \
            "extra adapters or plugins). Give the canvas a sized container and use colours from " \
            "`sureTheme.palette` and `sureTheme.colors`."
        else
          "the global `#{library.global}`."
        end
      end

      def capability_section(capability)
        operation = openapi.dig("paths", capability.api_path, "get") || {}
        [
          "### #{capability.name}",
          capability.description,
          arguments_text(capability, operation),
          "Returns:\n#{render_schema(response_schema(operation), 0, [])}"
        ].join("\n\n")
      end

      def arguments_text(capability, operation)
        return "Arguments: none. Call it with `{}`." if capability.params.empty?

        documented = (operation["parameters"] || []).index_by { |parameter| parameter["name"] }
        lines = capability.params.map do |name|
          parameter = documented[name] || {}
          type = type_label(resolve(parameter["schema"] || {}).first)
          description = parameter["description"].present? ? ": #{one_line(parameter["description"])}" : ""
          "- `#{name}` (#{type})#{description}"
        end
        "Arguments (one object; every field is optional; no other field is accepted):\n#{lines.join("\n")}"
      end

      def response_schema(operation)
        operation.dig("responses", "200", "content", "application/json", "schema") || {}
      end

      def render_schema(schema, depth, seen)
        schema, name = resolve(schema)
        variants = schema["anyOf"] || schema["oneOf"]
        return variants.map { |v| "one of:\n#{render_schema(v, depth, seen)}" }.join("\n") if variants
        return name || "object" if depth > MAX_DEPTH || (name && seen.include?(name))

        seen += [ name ] if name
        case schema["type"]
        when "object" then render_object(schema, depth, seen)
        when "array" then "#{render_schema(schema["items"] || {}, depth, seen)}[]"
        else type_label(schema)
        end
      end

      def render_object(schema, depth, seen)
        properties = schema["properties"] || {}
        return "object" if properties.empty?

        required = schema["required"] || []
        indent = "  " * (depth + 1)
        lines = properties.map do |key, property|
          optional = required.include?(key) ? "" : "?"
          resolved, = resolve(property)
          description = resolved["description"].presence || property["description"].presence
          note = description ? "  // #{one_line(description)}" : ""
          "#{indent}#{key}#{optional}: #{render_schema(property, depth + 1, seen)}#{note}"
        end
        "{\n#{lines.join("\n")}\n#{"  " * depth}}"
      end

      def type_label(schema)
        label = schema["type"].presence || "any"
        label += " (#{schema["format"]})" if schema["format"]
        label += " = #{schema["enum"].map(&:inspect).join(" | ")}" if schema["enum"]
        label += " | null" if schema["nullable"]
        label
      end

      def resolve(schema)
        ref = schema["$ref"]
        return [ schema, nil ] unless ref

        name = ref.split("/").last
        [ openapi.dig("components", "schemas", name) || {}, name ]
      end

      def one_line(text)
        text.to_s.squish.truncate(DESCRIPTION_LIMIT)
      end

      def openapi
        @openapi ||= OPENAPI.file? ? YAML.safe_load_file(OPENAPI, aliases: true) : {}
      end
  end
end
