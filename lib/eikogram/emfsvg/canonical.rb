# frozen_string_literal: true

require "bigdecimal"
require "strscan"

module Eikogram
  module Emfsvg
    # Opt-in post-processor that rewrites an SVG string into a canonical byte
    # form. The default renderer output keeps byte parity with libemf2svg; this
    # step is separate and never runs unless called.
    #
    #   Eikogram::Emfsvg::Canonical.call(svg_string) # => canonical SVG string
    #
    # Rules (each one is idempotent, so call(call(x)) == call(x)):
    #
    # * Document: one fixed XML declaration (<?xml version="1.0" encoding="UTF-8"?>),
    #   then the root element, then a final LF. Comments and processing
    #   instructions are dropped. A DOCTYPE and references to its internal
    #   entities are preserved without expanding them. CR and CRLF become LF.
    # * Attribute order: xmlns, then xmlns:* sorted by prefix, then id, then
    #   every other attribute sorted by qualified name (byte order). Whitespace
    #   around "=" is dropped, so libemf2svg's `style ="..."` becomes `style="..."`.
    # * Numbers: in NUMBER_ATTRIBUTES and LIST_ATTRIBUTES every number is rounded
    #   half-even to PRECISION decimals, written without exponent, trailing zeros,
    #   a trailing dot or a "+" sign, and -0 becomes 0. List attributes (path
    #   data, points, transforms, viewBox, dash arrays) are re-tokenised: tokens
    #   are separated by one space, commas are dropped, and "(" / ")" bind to
    #   their neighbours, e.g. `translate(0 0)` and `M 1 1 L 2 2 Z`. Compact arc
    #   flags are split (`A10 10 0 0110 10` -> `A 10 10 0 0 1 10 10`).
    #   Dash lengths keep their units and percent signs. Positive exponents
    #   above Float::MAX_10_EXP raise FormatError to bound decimal expansion.
    # * libemf2svg typos: a split second translate argument `0.00 00` is read as 0.
    # * style: split at top-level semicolons, trim each declaration and join
    #   with ";" without a trailing ";". Quoted strings keep their whitespace.
    #   Numeric properties and dash arrays follow the same rules as attributes.
    # * Input: a binary string is read as UTF-8 bytes; invalid UTF-8 raises
    #   FormatError.
    # * IDs: renamed id1, id2, ... in document order; every url(#...) reference
    #   (quoted or not, in attributes and in <style> text; a rewritten one is
    #   written unquoted), fragment href, CSS ID selector, SMIL timing reference
    #   and ARIA ID reference that names a known ID is rewritten.
    #   A reference to an undefined ID is kept as written, and generated names
    #   skip it so it stays dangling.
    # * Elements: element and attribute names and namespace prefixes are kept.
    #   An element with no content is written as `<name/>`.
    # * Text: CDATA sections become escaped text. Inside text-content elements
    #   (TEXT_ELEMENTS and their descendants) text is kept exactly and no
    #   whitespace is added. Elsewhere text is stripped, whitespace-only text is
    #   dropped, and each tag or text run ends with LF.
    # * Escaping follows SvgBuilder: strip XML-illegal characters, escape & < >
    #   in text and also escape " in attributes.
    #   CR is written as &#13;. In attributes, literal LF and tab become spaces
    #   while referenced LF and tab are written as &#10; and &#9;.
    module Canonical
      PRECISION = 4

      NUMBER_ATTRIBUTES = %w[
        x y x1 y1 x2 y2 cx cy r rx ry fx fy dx dy width height
        stroke-width stroke-miterlimit stroke-dashoffset font-size
        opacity fill-opacity stroke-opacity stop-opacity offset
      ].freeze

      LIST_ATTRIBUTES = %w[
        d points transform gradientTransform patternTransform viewBox stroke-dasharray
      ].freeze

      TEXT_ELEMENTS = %w[text tspan textPath title desc style script].freeze

      XML_DECLARATION = %(<?xml version="1.0" encoding="UTF-8"?>\n)

      NUMBER = /[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?/
      # Match CSS arguments and operands without touching digits in identifiers.
      CSS_NUMBER = %r{(?:\A|(?<=[\s,(*/]))#{NUMBER}}
      SIMPLE_NUMBER = /\A(-?)(\d+)(?:\.(\d{0,#{PRECISION}}))?\z/
      NAME = %r{[^\s<>/=!?"']+}
      START_TAG = /<(#{NAME})/
      END_TAG = %r{</(#{NAME})\s*>}
      ATTRIBUTE = /\s*(#{NAME})\s*=\s*(?:"([^"]*)"|'([^']*)')/
      NAMESPACE = /\Axmlns(?::|\z)/
      CSS_LITERAL = %r{/\*.*?\*/|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\\.}m
      URL_REFERENCE = /(?<![[:alnum:]_-])url\(\s*(["']?)#([^)\s"']+)\1\s*\)/i
      CSS_URL_TOKEN = /#{CSS_LITERAL}|#{URL_REFERENCE}/
      STYLE_DELIMITER = /#{CSS_LITERAL}|[(){}\[\];]/
      ARC_COMMANDS = %w[A a].freeze
      ARC_FLAG_POSITIONS = [3, 4].freeze
      ENTITY_NAME = /[[:alpha:]_:][[:alnum:]_.:-]*/
      ENTITY = /&(?:#x([0-9a-fA-F]+)|#(\d+)|(#{ENTITY_NAME}));/
      INTERNAL_ENTITY = /<!ENTITY\s+(#{ENTITY_NAME})\s+["']/
      # XML-illegal characters cannot survive decoding. Reserve one to mark
      # declared references, distinct from literal "&name;" in CDATA or text.
      ENTITY_MARK = "\x01"
      NAMED_ENTITIES = { "amp" => "&", "lt" => "<", "gt" => ">", "quot" => '"', "apos" => "'" }.freeze
      PARENTHESES = %w[( )].freeze
      TYPO_TRANSLATE = /\btranslate\s*\(\s*(#{NUMBER})(?:\s*,\s*|\s+)0\.00 00\s*\)/

      Element = Struct.new(:name, :attributes, :children)

      # Use the same matches to reserve dangling names and to rewrite known IDs.
      module References
        ARIA = %w[aria-activedescendant aria-controls aria-describedby aria-details
                  aria-errormessage aria-flowto aria-labelledby aria-owns].freeze
        TIMING = /(?:\A|(?<=;))\s*\K[[:alpha:]_][[:alnum:]_.:-]*(?=\.[[:alpha:]_])/
        CSS_ESCAPE = /\\(?:([0-9a-fA-F]{1,6})\s?|(.))/
        CSS_TOKEN = /#{CSS_URL_TOKEN}|@[\w-]+|[{};]|#(?:[[:alnum:]_-]|#{CSS_ESCAPE})+/

        def self.attribute(local)
          case local
          when "href" then /\A#\K.+\z/m
          when "begin", "end" then TIMING
          when *ARIA then /\S+/
          end
        end

        # A hash in a declaration can be a colour. Match selectors only in
        # rule headers, skipping comments and strings as complete tokens.
        def self.stylesheet(value)
          selectors = true
          at_rule = nil
          value.gsub(CSS_TOKEN) do |token|
            if (url_id = Regexp.last_match(2))
              target = yield url_id
              next target ? "url(##{target})" : token
            end

            case token[0]
            when "{"
              selectors = %w[@media @supports @layer @container @scope].include?(at_rule)
              at_rule = nil
            when "}"
              selectors = true
            when "@"
              at_rule = token.downcase
            when ";"
              at_rule = nil
            when "#"
              next token unless selectors && !at_rule

              target = yield css_id(token)
              next "##{target}" if target
            end
            token
          end
        end

        def self.css_id(token)
          token.delete_prefix("#").gsub(CSS_ESCAPE) do
            Regexp.last_match(2) || Regexp.last_match(1).to_i(16).chr(Encoding::UTF_8)
          rescue RangeError
            "\uFFFD"
          end
        end
      end

      class << self
        def call(svg)
          prolog, root = Parser.new(utf8(svg).gsub(/\r\n?/, "\n")).parse
          ids = collect_ids(root)
          out = +XML_DECLARATION
          prolog.each { |doctype| out << doctype << "\n" }
          Writer.new(out, ids).element(root, preserve: false)
          out << "\n"
        end

        def number(token)
          if (m = SIMPLE_NUMBER.match(token))
            integer = m[2].sub(/\A0+(?=\d)/, "")
            fraction = m[3].to_s.sub(/0+\z/, "")
            text = fraction.empty? ? integer : "#{integer}.#{fraction}"
            return text == "0" || m[1].empty? ? text : "-#{text}"
          end

          decimal_number(token)
        end

        private

        # Binary strings (File.binread) are read as UTF-8 bytes; other
        # encodings are transcoded. Bytes that are not UTF-8 raise FormatError.
        def utf8(svg)
          text = svg.to_s
          text = text.dup.force_encoding(Encoding::UTF_8) if text.encoding == Encoding::BINARY
          text = text.encode(Encoding::UTF_8)
          raise FormatError, "SVG is not valid UTF-8" unless text.valid_encoding?

          text
        rescue EncodingError => e
          raise FormatError, "SVG cannot be read as UTF-8: #{e.message}"
        end

        def decimal_number(token)
          # Check the shift before BigDecimal can expand it or overflow. Limit
          # the digit count before converting the exponent itself to an integer.
          exponent = token[/[eE]\+?0*([1-9]\d*)\z/, 1]
          if exponent && (exponent.size > Float::MAX_10_EXP.to_s.size || exponent.to_i > Float::MAX_10_EXP)
            raise FormatError, "SVG number exponent exceeds #{Float::MAX_10_EXP}"
          end

          literal = token.delete_prefix("+").sub(/\A(-?)\./, '\10.').sub(/\.(?=[eE]|\z)/, "")
          text = BigDecimal(literal).round(PRECISION, BigDecimal::ROUND_HALF_EVEN).to_s("F")
          text = text.sub(/\.?0+\z/, "") if text.include?(".")
          text == "-0" ? "0" : text
        end

        # Defined IDs in document order map to id1, id2, ... A reference to an
        # undefined ID is written unchanged, so generated names skip every such
        # name; otherwise a dangling reference would start to point at an
        # unrelated renamed element.
        def collect_ids(root)
          defined = []
          referenced = []
          stack = [root]
          until stack.empty?
            node = stack.pop
            defined << node.attributes["id"] if node.attributes.key?("id")
            node.attributes.each do |name, value|
              next if NAMESPACE.match?(name)

              pattern = References.attribute(name.split(":").last)
              referenced.concat(value.scan(pattern)) if pattern
              value.scan(CSS_URL_TOKEN) { |_, id| referenced << id if id } if value.match?(/url\(/i)
            end
            node.children.reverse_each do |child|
              if child.is_a?(Element)
                stack << child
              elsif node.name.split(":").last == "style"
                References.stylesheet(child) do |id|
                  referenced << id
                  nil
                end
              end
            end
          end
          generated_names(defined.uniq, (referenced - defined).to_h { |name| [name, true] })
        end

        def generated_names(defined, reserved)
          counter = 0
          defined.to_h do |id|
            counter += 1
            counter += 1 while reserved.key?("id#{counter}")
            [id, "id#{counter}"]
          end
        end
      end

      # Minimal XML reader for SVG: elements, attributes, text, CDATA,
      # comments, processing instructions and a DOCTYPE.
      class Parser
        def initialize(source)
          @scanner = StringScanner.new(source)
          @entities = NAMED_ENTITIES.dup
        end

        def parse
          prolog = []
          root = nil
          stack = []
          until @scanner.eos?
            if (text = @scanner.scan(/[^<]+/))
              append_text(stack, decode(text))
            elsif @scanner.scan(/<!--.*?-->/m) || @scanner.scan(/<\?.*?\?>/m)
              next
            elsif @scanner.scan(/<!\[CDATA\[(.*?)\]\]>/m)
              append_text(stack, strip_illegal(@scanner[1]))
            elsif (doctype = @scanner.scan(/<!DOCTYPE(?:[^\[>]|\[[^\]]*\])*>/m))
              doctype.scan(INTERNAL_ENTITY) do |name,|
                @entities[name] ||= "#{ENTITY_MARK}#{name};"
              end
              prolog << doctype
            elsif @scanner.scan(END_TAG)
              close(stack, @scanner[1])
            elsif @scanner.scan(START_TAG)
              element = start_tag(@scanner[1])
              raise FormatError, "SVG has more than one root element" if stack.empty? && root

              (stack.empty? ? root = element : stack.last.children << element)
              stack << element unless @scanner.matched.end_with?("/>")
            else
              raise FormatError, "malformed SVG markup at byte #{@scanner.pos}"
            end
          end
          raise FormatError, "unclosed SVG element <#{stack.last.name}>" unless stack.empty?
          raise FormatError, "SVG has no root element" unless root

          [prolog, root]
        end

        private

        def strip_illegal(text)
          bytes = text.b
          return text unless bytes.match?(SvgBuilder::ILLEGAL_XML_BYTES)

          bytes.gsub(SvgBuilder::ILLEGAL_XML_BYTES, "").force_encoding(Encoding::UTF_8)
        end

        def decode(text)
          text = strip_illegal(text)
          return text unless text.include?("&")

          text.gsub(ENTITY) do |reference|
            hex, decimal, name = Regexp.last_match.captures
            next @entities.fetch(name, reference) if name

            strip_illegal((hex ? hex.to_i(16) : decimal.to_i).chr(Encoding::UTF_8))
          rescue RangeError
            raise FormatError, "invalid SVG character reference #{reference}"
          end
        end

        def start_tag(name)
          attributes = {}
          while @scanner.scan(ATTRIBUTE)
            # XML normalises literal whitespace before resolving character references.
            raw = @scanner[2] || @scanner[3]
            attributes[@scanner[1]] = decode(raw.tr("\n\t", " "))
          end
          raise FormatError, "malformed start tag <#{name}> at byte #{@scanner.pos}" unless @scanner.scan(%r{\s*/?>})

          Element.new(name, attributes, [])
        end

        def close(stack, name)
          open = stack.pop
          return if open&.name == name

          raise FormatError, "unexpected </#{name}> at byte #{@scanner.pos}"
        end

        def append_text(stack, text)
          return if stack.empty? # whitespace (or stray text) outside the root

          children = stack.last.children
          children.last.is_a?(String) ? children[-1] = children.last + text : children << text
        end
      end

      # Serialises the parsed tree in canonical form into an output buffer.
      class Writer
        def initialize(out, ids)
          @out = out
          @ids = ids
        end

        def element(node, preserve:)
          preserve ||= TEXT_ELEMENTS.include?(node.name.split(":").last)
          children = content(node.children, preserve)
          @out << "<" << node.name
          attributes(node).each { |name, value| @out << " " << name << '="' << escape_attribute(value) << '"' }
          return @out << "/>" if children.empty?

          @out << ">"
          @out << "\n" unless preserve
          stylesheet = node.name.split(":").last == "style"
          children.each do |child|
            if child.is_a?(String)
              child = References.stylesheet(child) { |id| @ids[id] } if stylesheet
              @out << escape_text(child)
            else
              element(child, preserve: preserve)
            end
            @out << "\n" unless preserve
          end
          @out << "</" << node.name << ">"
        end

        private

        def content(children, preserve)
          return children.reject { |child| child == "" } if preserve

          children.filter_map do |child|
            next child unless child.is_a?(String)

            stripped = child.strip
            stripped unless stripped.empty?
          end
        end

        def attributes(node)
          node.attributes
              .map { |name, value| [name, canonical_value(name, value)] }
              .sort_by { |name, _| attribute_key(name) }
        end

        def attribute_key(name)
          if name == "xmlns" then [0, ""]
          elsif name.start_with?("xmlns:") then [1, name]
          elsif name == "id" then [2, ""]
          else
            [3, name]
          end
        end

        def canonical_value(name, value)
          return value if NAMESPACE.match?(name)

          local = name.split(":").last
          return @ids.fetch(value, value) if name == "id"
          if (pattern = References.attribute(local))
            return value.gsub(pattern) { |id| @ids.fetch(id, id) }
          end
          # An entity can supply any part of a list or declaration, including
          # separators. Re-tokenising it would change the reference itself.
          return urls(value) if value.include?(ENTITY_MARK)
          return style(value) if local == "style"
          return list(local, value) if LIST_ATTRIBUTES.include?(local)
          return numbers(value.strip) if NUMBER_ATTRIBUTES.include?(local)

          urls(value)
        end

        def urls(value)
          return value unless value.match?(/url\(/i)

          value.gsub(CSS_URL_TOKEN) do |token|
            target = @ids[Regexp.last_match(2)]
            target ? "url(##{target})" : token
          end
        end

        def declarations(value)
          parts = []
          start = 0
          depth = 0
          value.scan(STYLE_DELIMITER) do |token|
            case token
            when "(", "[", "{" then depth += 1
            when ")", "]", "}" then depth -= 1 if depth.positive?
            when ";"
              next unless depth.zero?

              parts << value[start...Regexp.last_match.begin(0)]
              start = Regexp.last_match.end(0)
            end
          end
          parts << value[start..]
        end

        def style(value)
          declarations(urls(value)).filter_map do |declaration|
            property, separator, rest = declaration.partition(":")
            property = property.strip
            next if property.empty?
            next property if separator.empty?

            "#{property}:#{style_value(property.downcase, rest.strip)}"
          end.join(";")
        end

        def style_value(property, value)
          return dash_array(value) if property == "stroke-dasharray"
          return value unless NUMBER_ATTRIBUTES.include?(property) || property == "transform"

          numbers(value)
        end

        def numbers(value)
          value.gsub(CSS_NUMBER) { |token| Canonical.number(token) }
        end

        def dash_array(value)
          lengths = numbers(value)
          return lengths if lengths.include?("(") # Commas in CSS functions delimit arguments.

          lengths.gsub(/[\s,]+/, " ")
        end

        def list(local, value)
          return dash_array(value.strip) if local == "stroke-dasharray"

          value = value.gsub(TYPO_TRANSLATE, 'translate(\1 0)') if local == "transform"
          word = local == "d" ? /[A-Za-z]/ : /[A-Za-z]+/
          scanner = StringScanner.new(value)
          out = +""
          glue = true
          command = nil
          argument = 0
          until scanner.skip(/[\s,]*/) && scanner.eos?
            flag = ARC_COMMANDS.include?(command) && ARC_FLAG_POSITIONS.include?(argument % 7)
            token = list_token(scanner, word, flag)
            if token.match?(/\A[A-Za-z]/)
              command = token
              argument = 0
            elsif !PARENTHESES.include?(token)
              argument += 1
            end
            if PARENTHESES.include?(token)
              out << token
              glue = token == "("
            else
              out << " " unless glue
              out << token
              glue = false
            end
          end
          out
        end

        # An arc's large-arc and sweep flags are one character each and may be
        # written without separators (`0110 10` is 0, 1, 10, 10).
        def list_token(scanner, word, flag)
          (flag && scanner.scan(/[01]/)) ||
            scanner.scan(NUMBER)&.then { |n| Canonical.number(n) } ||
            scanner.scan(word) || scanner.getch
        end

        # Literal LF and tab would be read back as spaces in attributes.
        def escape_attribute(value)
          escape_text(value).gsub('"', "&quot;").gsub("\n", "&#10;").gsub("\t", "&#9;")
        end

        def escape_text(value)
          value.gsub("&", "&amp;").gsub(ENTITY_MARK, "&").gsub("<", "&lt;").gsub(">", "&gt;").gsub("\r", "&#13;")
        end
      end
    end
  end
end
