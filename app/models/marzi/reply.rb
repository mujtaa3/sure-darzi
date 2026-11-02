# A model's reply, checked before anything is saved. The reply is untrusted
# text: the user approves capabilities by their registry descriptions, never
# by anything the model wrote about them.
module Marzi
  class Reply
    # darzi's DEFAULT_FORBIDDEN_TEXT: the runtime refuses to render a widget that
    # contains any of these, so the reply is refused here first.
    FORBIDDEN_TEXT = %w[RTCPeerConnection RTCDataChannel RTCSessionDescription RTCIceCandidate].freeze
    TITLE_LIMIT = 80

    Invalid = Class.new(StandardError)

    attr_reader :title, :capabilities, :libs, :html

    def self.parse(text)
      new(text.to_s)
    end

    def initialize(text)
      head, separator, rest = text.partition("<widget>")
      body_end = rest.rindex("</widget>")
      raise Invalid, I18n.t("marzi.reply.no_widget") if separator.empty? || body_end.nil?

      @html = rest[0...body_end].strip
      @title = block(head, "title").squish.truncate(TITLE_LIMIT)
      @capabilities = list(block(head, "capabilities"))
      @libs = list(block(head, "libs")) - [ "theme" ]
      check!
    end

    private
      def block(text, name)
        text[%r{<#{name}>(.*?)</#{name}>}m, 1].to_s
      end

      def list(text)
        text.split(",").map(&:strip).reject(&:blank?).uniq
      end

      def check!
        raise Invalid, I18n.t("marzi.reply.no_title") if title.blank?
        raise Invalid, I18n.t("marzi.reply.empty_widget") if html.blank?

        unknown = capabilities - Capability.names
        raise Invalid, I18n.t("marzi.reply.unknown_capabilities", names: unknown.join(", ")) if unknown.any?

        unknown = libs - Library.names
        raise Invalid, I18n.t("marzi.reply.unknown_libraries", names: unknown.join(", ")) if unknown.any?

        forbidden = FORBIDDEN_TEXT.select { |word| html.include?(word) }
        raise Invalid, I18n.t("marzi.reply.forbidden_text", words: forbidden.join(", ")) if forbidden.any?

        raise Invalid, I18n.t("marzi.reply.too_long") if html.bytesize > MarziWidget::HTML_LIMIT
      end
  end
end
