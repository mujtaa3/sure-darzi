# marzi's prompt templates, filled for one request. Each template starts with a
# header for the host's developers; the prompt is the text after the first
# "---" line. Locally the templates come from the marzi checkout
# (config.x.marzi.prompts_dir); otherwise from vendor/marzi/prompts.
module Marzi
  class Prompt
    TEMPLATES = %w[widget-author widget-refine widget-repair].freeze
    SLOT = /\{\{([A-Z]+)\}\}/
    Missing = Class.new(StandardError)

    class << self
      def dir
        Pathname(Rails.configuration.x.marzi.prompts_dir.presence || Rails.root.join("vendor/marzi/prompts"))
      end

      def available?
        TEMPLATES.all? { |name| dir.join("#{name}.md").file? }
      end

      def render(name, **slots)
        new(name).render(**slots)
      end
    end

    def initialize(name)
      raise ArgumentError, "unknown marzi prompt #{name}" unless TEMPLATES.include?(name)

      @path = self.class.dir.join("#{name}.md")
    end

    # Every slot is filled in one pass, so text inserted for one slot is never
    # read as another slot, and no "$" or "\\" in it is expanded.
    def render(**slots)
      raise Missing, "no marzi prompt at #{@path}" unless @path.file?

      body = @path.read.split("\n---\n", 2).last.lstrip
      values = slots.to_h { |name, value| [ name.to_s.upcase, value.to_s ] }
      missing = body.scan(SLOT).flatten.uniq - values.keys
      raise Missing, "#{@path.basename} needs #{missing.join(", ")}" if missing.any?

      body.gsub(SLOT) { values.fetch(Regexp.last_match(1)) }
    end
  end
end
