require "strscan"

# The widget runtime was renamed from marzi to darzi. A widget's frame now has a
# `darzi` object and no `marzi` object, so saved code that names the old one
# fails with a ReferenceError.
#
# Code is saved in three places: `html`, the `html` of the undo version in
# `previous`, and the `html` of an open change in `refinements`. Nothing else is
# code. `prompt`, `title`, `error`, `state`, the other keys of those two columns
# and `updated_at` stay as they are.
#
# Both names have five letters, so every line and column in the code stays the
# same, and so does its size against MarziWidget::HTML_LIMIT.
class RenameWidgetRuntimeToDarzi < ActiveRecord::Migration[8.1]
  class Widget < ActiveRecord::Base
    self.table_name = "marzi_widgets"
  end

  # Changes the runtime's name in one widget's code, and nothing that only looks
  # like it: the same word can be a CSS class, an element id, a key of the
  # widget's saved state or visible text.
  #
  # - Markup, CSS and text outside code do not change.
  # - In a <script> or an inline event handler, the API by name (`marzi.call`,
  #   `window.marzi`, "marzi/saveState") changes anywhere, also in a string or a
  #   comment, because a string can hold code that the widget inserts later.
  # - The word alone changes only where it is an identifier in code, for example
  #   `typeof marzi`. A property of another object (`other.marzi`), a key
  #   (`{ marzi: 1 }`) and any other string (`"marzi"`) do not change.
  class RuntimeNames
    METHODS = "call|saveState|loadState".freeze
    CHANNEL_METHODS = "saveState|loadState|fault".freeze
    GLOBALS = %w[window globalThis self].freeze
    END_OF_NAME = '(?![\w$\-])'.freeze

    CODE = %r{(?<open><script\b[^>]*>)(?<body>.*?)(?<close></script\s*>|\z)|(?<attr>\son[a-z]+\s*=\s*)(?<quote>["'])(?<handler>.*?)\k<quote>}mi
    COMMENT = %r{//[^\n]*|/\*.*?(?:\*/|\z)}m
    STRING = /"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?/m
    REGEXP = %r{/(?:[^/\\\[\n]|\\.|\[(?:[^\]\\\n]|\\.)*\])+/[a-z]*}
    NUMBER = /\d[\w.]*/
    IDENTIFIER = /[\p{L}_$][\p{L}\p{N}_$]*/
    # After one of these words, a slash starts a regular expression.
    WORDS_BEFORE_A_VALUE = %w[return typeof instanceof in of void delete new throw case do else yield await].freeze

    def initialize(from, to)
      @from = from
      @to = to
      @api = %r{(?<![\w$.\-/])#{from}(?=\s*\??\.\s*(?:#{METHODS})#{END_OF_NAME})|(?<=window\.|globalThis\.|self\.)#{from}#{END_OF_NAME}|(?<![\w$\-])#{from}(?=/(?:#{CHANNEL_METHODS})#{END_OF_NAME})}
      @word = /(?<![\w$\-])#{from}#{END_OF_NAME}/
    end

    def rewrite(html)
      html.gsub(CODE) do
        match = Regexp.last_match
        if match[:open]
          "#{match[:open]}#{code(match[:body])}#{match[:close]}"
        else
          "#{match[:attr]}#{match[:quote]}#{code(match[:handler])}#{match[:quote]}"
        end
      end
    end

    # How often the old word is in this text as a word of its own.
    def count(text)
      text.scan(@word).size
    end

    private
      def code(text)
        out = +""
        scan_code(StringScanner.new(text), out)
        out
      end

      # Reads JavaScript one token at a time. A wrong guess here (a regular
      # expression that looks like a division) can only leave the word alone,
      # and the migration reports each word that it leaves.
      def scan_code(scanner, out, in_template: false)
        before = [ nil, nil ] # the last two tokens
        depth = 0
        until scanner.eos?
          if scanner.scan(COMMENT)
            out << scanner.matched.gsub(@api, @to)
            next
          elsif scanner.scan(/\s+/)
            out << scanner.matched
            next
          elsif in_template && depth.zero? && scanner.check(/\}/)
            return
          end

          token =
            if scanner.scan(STRING)
              out << string(scanner, scanner.matched, before)
              :value
            elsif scanner.skip(/`/)
              out << "`"
              scan_template(scanner, out)
              :value
            elsif scanner.check(%r{/}) && slash_starts_regexp?(before.last) && scanner.scan(REGEXP)
              out << scanner.matched
              :value
            elsif scanner.scan(NUMBER)
              out << scanner.matched
              :value
            elsif scanner.scan(IDENTIFIER)
              word = scanner.matched
              out << (word == @from && runtime_identifier?(scanner, before) ? @to : word)
              word
            elsif scanner.skip(/\?\./)
              out << "?."
              "."
            else
              char = scanner.getch
              depth += 1 if char == "{"
              depth -= 1 if char == "}"
              out << char
              char
            end
          before = [ before.last, token ]
        end
      end

      # Text between backticks can hold the API by name. Each ${...} is code.
      def scan_template(scanner, out)
        until scanner.eos?
          if scanner.scan(/(?:[^`\\$]|\\.|\$(?!\{))+/m)
            out << scanner.matched.gsub(@api, @to)
          elsif scanner.skip(/\$\{/)
            out << "${"
            scan_code(scanner, out, in_template: true)
            out << "}" if scanner.skip(/\}/)
          elsif scanner.skip(/`/)
            out << "`"
            return
          else
            out << scanner.getch
          end
        end
      end

      def string(scanner, token, before)
        quote = token[0]
        return token.gsub(@api, @to) unless token == "#{quote}#{@from}#{quote}"

        indexes_a_global = before.last == "[" && GLOBALS.include?(before.first)
        tested_on_a_global = scanner.check(/\s+in\s+(?:#{GLOBALS.join("|")})\b/)
        indexes_a_global || tested_on_a_global ? "#{quote}#{@to}#{quote}" : token
      end

      def runtime_identifier?(scanner, before)
        return GLOBALS.include?(before.first) if before.last == "."

        object_key = scanner.check(/\s*:/) && [ "{", "," ].include?(before.last)
        !object_key
      end

      def slash_starts_regexp?(token)
        return true if token.nil?
        return false if token == :value || [ ")", "]", "}" ].include?(token)

        token.match?(/\A#{IDENTIFIER}\z/) ? WORDS_BEFORE_A_VALUE.include?(token) : true
      end
  end

  def up
    rename("marzi", "darzi")
  end

  def down
    rename("darzi", "marzi")
  end

  private
    # Reports ids and counts only: a widget's code stays out of the log.
    def rename(from, to)
      names = RuntimeNames.new(from, to)
      read = changed = 0
      Widget.find_each do |widget|
        read += 1
        changes = changes_for(widget, names)
        if changes.any?
          widget.update_columns(changes)
          changed += 1
        end
        left = saved_code(widget.reload).sum { |code| names.count(code) }
        say "widget #{widget.id}: the word #{from} is still in its code #{left} time(s), not as a runtime name. Read it by hand.", true if left.positive?
      end
      say "#{read} widget(s) read, #{changed} changed"
    end

    def changes_for(widget, names)
      {
        html: widget.html && names.rewrite(widget.html),
        previous: rewrite_version(widget.previous, names),
        refinements: widget.refinements.map { |change| rewrite_version(change, names) }
      }.reject { |column, value| value == widget[column] }
    end

    def rewrite_version(version, names)
      return version unless version.is_a?(Hash) && version["html"].is_a?(String)

      version.merge("html" => names.rewrite(version["html"]))
    end

    def saved_code(widget)
      versions = [ widget.previous, *widget.refinements ].grep(Hash)
      [ widget.html, *versions.map { |version| version["html"] } ].grep(String)
    end
end
