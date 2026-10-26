# A script error the browser reported for a widget, in the form marzi's repair
# prompt expects. The widget wrote the message, and browsers copy data into
# error messages, so it is cleaned and clamped, and the user sees it before it
# is sent.
module Marzi
  class Fault < Data.define(:name, :message, :line, :column)
    NAME_LIMIT = 40
    MESSAGE_LIMIT = 500

    def self.from_params(params)
      params = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h
      new(
        name: clean(params["name"] || params[:name], NAME_LIMIT).presence,
        message: clean(params["message"] || params[:message], MESSAGE_LIMIT),
        line: positive(params["line"] || params[:line]),
        column: positive(params["column"] || params[:column])
      )
    end

    def self.clean(text, limit)
      text.to_s.scrub("").gsub(/[[:cntrl:]]/, " ").tr("`", "'").squish.truncate(limit)
    end

    def self.positive(value)
      number = Integer(value.to_s, exception: false)
      number if number&.positive?
    end

    def to_prompt
      where = if line
        column ? "line #{line}, column #{column} of the code above" : "line #{line} of the code above"
      else
        "not reported"
      end
      [ ("Error: #{name}" if name), "Message: #{message}", "Where: #{where}" ].compact.join("\n")
    end
  end
end
