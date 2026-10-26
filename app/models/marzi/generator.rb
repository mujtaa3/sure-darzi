# Asks Claude to write a widget. The prompt holds the user's request, the
# capability and library docs and, for refine and repair, the widget's current
# code. It never holds household data: widgets fetch data in the browser.
#
# Claude Opus 5.5, streamed, at high effort. A request the model declines on
# policy grounds is retried server-side on the model Anthropic recommends
# (`fallbacks: "default"`).
module Marzi
  class Generator
    MODEL = "claude-opus-5-5"
    MAX_TOKENS = 128_000
    FALLBACK_BETA = "server-side-fallback-2026-07-01"
    TIMEOUT = 1800 # seconds: a long widget at high effort can take minutes

    Error = Class.new(StandardError)
    Result = Data.define(:text, :stop_reason, :served_model, :fallback_used, :usage)

    class << self
      # The same key Sure's own assistant uses.
      def access_token
        ENV["ANTHROPIC_ACCESS_TOKEN"].presence || ENV["ANTHROPIC_API_KEY"].presence || Setting.anthropic_access_token.presence
      end

      def available?
        access_token.present? && Prompt.available?
      end
    end

    def initialize(client: nil)
      @client = client
    end

    # A checked reply and the call's record, or Error with a message for the user.
    def write(template, widget, request: nil, previous: nil, fault: nil)
      docs = CapabilityDocs.new(family: widget.family)
      prompt = Prompt.render(
        template,
        capabilities: docs.capabilities_text,
        libraries: docs.libraries_text,
        request: request || widget.prompt,
        previous: previous.to_s,
        fault: fault.to_s
      )
      result = complete(prompt)
      case result.stop_reason
      when "refusal" then raise Error, I18n.t("marzi.generator.refused")
      when "max_tokens" then raise Error, I18n.t("marzi.generator.too_long")
      end
      [ Reply.parse(result.text), result ]
    rescue Reply::Invalid, Prompt::Missing => e
      raise Error, e.message
    rescue ::Anthropic::Errors::APIError => e
      raise Error, I18n.t("marzi.generator.api_error", reason: api_reason(e))
    end

    def complete(prompt)
      stream = client.beta.messages.stream(
        model: MODEL,
        max_tokens: MAX_TOKENS,
        output_config: { effort: :high },
        betas: [ FALLBACK_BETA ],
        messages: [ { role: "user", content: prompt } ],
        request_options: { extra_body: { fallbacks: "default" }, timeout: TIMEOUT }
      )
      read(stream)
    end

    private
      def client
        @client ||= ::Anthropic::Client.new(api_key: self.class.access_token, timeout: TIMEOUT)
      end

      # anthropic 1.43.0 predates the `fallback` content block, so the stream is
      # read event by event rather than through accumulated_message. After a
      # fallback mid-stream, the fallback model continues the same text.
      def read(stream)
        text = +""
        model = nil
        fallback_to = nil
        stop = nil
        stream.each do |event|
          case event.type
          when :message_start then model = event.message.model.to_s
          when :text then text << event.text
          when :content_block_start
            block = event.content_block.to_h
            fallback_to = block.dig(:to, :model).to_s if block[:type].to_s == "fallback"
          when :message_stop then stop = event.message
          end
        end
        raise Error, I18n.t("marzi.generator.incomplete") unless stop

        usage = stop.usage.to_h
        iterations = Array(usage[:iterations]).map(&:to_h)
        fell_back = fallback_to.present? || iterations.any? { |entry| entry[:type].to_s == "fallback_message" }
        served = fallback_to.presence || iterations.reverse.filter_map { |entry| entry[:model] }.first || model
        Result.new(text: text, stop_reason: stop.stop_reason.to_s, served_model: served.to_s, fallback_used: fell_back, usage: usage)
      end

      def api_reason(error)
        status = error.respond_to?(:status) ? error.status : nil
        [ error.class.name.demodulize.underscore.humanize, status ].compact.join(", ")
      end
  end
end
