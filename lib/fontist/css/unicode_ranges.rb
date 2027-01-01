module Fontist
  module Css
    # Unicode block splitting for unicode-range subsetting of self-hosted
    # CSS bundles. Every block is a named, ordered set of codepoint ranges;
    # the order is fixed so exported file names and CSS rules are
    # deterministic.
    module UnicodeRanges
      TOKEN = /\A(?:u\+)?([0-9a-f]+)(?:-(?:u\+)?([0-9a-f]+))?\z/i

      # Standard Unicode blocks in a fixed order. Ranges are inclusive
      # [first, last] pairs and do not overlap; codepoints outside every
      # block are collected in the trailing "other" group.
      BLOCKS = RactorSupport.deep_freeze([
                                           ["latin", [[0x0000, 0x00FF]]],
                                           ["latin-ext", [[0x0100, 0x024F]]],
                                           ["ipa-extensions",
                                            [[0x0250, 0x02AF]]],
                                           ["spacing-modifiers",
                                            [[0x02B0, 0x02FF]]],
                                           ["combining-marks",
                                            [[0x0300, 0x036F]]],
                                           ["greek", [[0x0370, 0x03FF]]],
                                           ["cyrillic", [[0x0400, 0x052F]]],
                                           ["armenian", [[0x0530, 0x058F]]],
                                           ["hebrew", [[0x0590, 0x05FF]]],
                                           ["arabic", [[0x0600, 0x06FF]]],
                                           ["syriac", [[0x0700, 0x074F]]],
                                           ["thaana", [[0x0780, 0x07BF]]],
                                           ["devanagari", [[0x0900, 0x097F]]],
                                           ["bengali", [[0x0980, 0x09FF]]],
                                           ["gurmukhi", [[0x0A00, 0x0A7F]]],
                                           ["gujarati", [[0x0A80, 0x0AFF]]],
                                           ["oriya", [[0x0B00, 0x0B7F]]],
                                           ["tamil", [[0x0B80, 0x0BFF]]],
                                           ["telugu", [[0x0C00, 0x0C7F]]],
                                           ["kannada", [[0x0C80, 0x0CFF]]],
                                           ["malayalam", [[0x0D00, 0x0D7F]]],
                                           ["sinhala", [[0x0D80, 0x0DFF]]],
                                           ["thai", [[0x0E00, 0x0E7F]]],
                                           ["lao", [[0x0E80, 0x0EFF]]],
                                           ["tibetan", [[0x0F00, 0x0FFF]]],
                                           ["myanmar", [[0x1000, 0x109F]]],
                                           ["georgian", [[0x10A0, 0x10FF]]],
                                           ["hangul-jamo", [[0x1100, 0x11FF]]],
                                           ["ethiopic", [[0x1200, 0x137F]]],
                                           ["cherokee", [[0x13A0, 0x13FF]]],
                                           ["canadian-aboriginal",
                                            [[0x1400, 0x167F]]],
                                           ["ogham", [[0x1680, 0x169F]]],
                                           ["runic", [[0x16A0, 0x16FF]]],
                                           ["khmer", [[0x1780, 0x17FF]]],
                                           ["mongolian", [[0x1800, 0x18AF]]],
                                           ["latin-ext-additional",
                                            [[0x1E00, 0x1EFF]]],
                                           ["greek-ext", [[0x1F00, 0x1FFF]]],
                                           ["punctuation", [[0x2000, 0x206F]]],
                                           ["superscripts-subscripts",
                                            [[0x2070, 0x209F]]],
                                           ["currency", [[0x20A0, 0x20CF]]],
                                           ["letterlike", [[0x2100, 0x214F]]],
                                           ["number-forms", [[0x2150, 0x218F]]],
                                           ["arrows", [[0x2190, 0x21FF]]],
                                           ["math-operators",
                                            [[0x2200, 0x22FF]]],
                                           ["technical", [[0x2300, 0x23FF]]],
                                           ["control-pictures",
                                            [[0x2400, 0x243F]]],
                                           ["ocr", [[0x2440, 0x245F]]],
                                           ["enclosed-alnum",
                                            [[0x2460, 0x24FF]]],
                                           ["box-drawing", [[0x2500, 0x257F]]],
                                           ["block-elements",
                                            [[0x2580, 0x259F]]],
                                           ["geometric-shapes",
                                            [[0x25A0, 0x25FF]]],
                                           ["misc-symbols", [[0x2600, 0x26FF]]],
                                           ["dingbats", [[0x2700, 0x27BF]]],
                                           ["misc-math-symbols-a",
                                            [[0x27C0, 0x27EF]]],
                                           ["supplemental-arrows-a",
                                            [[0x27F0, 0x27FF]]],
                                           ["braille", [[0x2800, 0x28FF]]],
                                           ["supplemental-arrows-b",
                                            [[0x2900, 0x297F]]],
                                           ["misc-math-symbols-b",
                                            [[0x2980, 0x29FF]]],
                                           ["supplemental-math-operators",
                                            [[0x2A00, 0x2AFF]]],
                                           ["misc-symbols-arrows",
                                            [[0x2B00, 0x2BFF]]],
                                           ["glagolitic", [[0x2C00, 0x2C5F]]],
                                           ["coptic", [[0x2C80, 0x2CFF]]],
                                           ["georgian-supplement",
                                            [[0x2D00, 0x2D2F]]],
                                           ["tifinagh", [[0x2D30, 0x2D7F]]],
                                           ["ethiopic-extended",
                                            [[0x2D80, 0x2DDF]]],
                                           ["supplemental-punctuation",
                                            [[0x2E00, 0x2E7F]]],
                                           ["cjk-radicals", [[0x2E80, 0x2EFF]]],
                                           ["kangxi-radicals",
                                            [[0x2F00, 0x2FDF]]],
                                           ["ideographic-description",
                                            [[0x2FF0, 0x2FFF]]],
                                           ["cjk-symbols", [[0x3000, 0x303F]]],
                                           ["hiragana", [[0x3040, 0x309F]]],
                                           ["katakana", [[0x30A0, 0x30FF]]],
                                           ["bopomofo", [[0x3100, 0x312F]]],
                                           ["hangul-compat-jamo",
                                            [[0x3130, 0x318F]]],
                                           ["kanbun", [[0x3190, 0x319F]]],
                                           ["bopomofo-extended",
                                            [[0x31A0, 0x31BF]]],
                                           ["cjk-strokes", [[0x31C0, 0x31EF]]],
                                           ["katakana-phonetic",
                                            [[0x31F0, 0x31FF]]],
                                           ["enclosed-cjk-letters",
                                            [[0x3200, 0x32FF]]],
                                           ["cjk-compat", [[0x3300, 0x33FF]]],
                                           ["cjk-unified-ext-a",
                                            [[0x3400, 0x4DBF]]],
                                           ["cjk-unified", [[0x4E00, 0x9FFF]]],
                                           ["yi", [[0xA000, 0xA48F]]],
                                           ["lisu", [[0xA4D0, 0xA4FF]]],
                                           ["vai", [[0xA500, 0xA63F]]],
                                           ["cyrillic-ext-b",
                                            [[0xA640, 0xA69F]]],
                                           ["bamum", [[0xA6A0, 0xA6FF]]],
                                           ["syloti-nagri", [[0xA800, 0xA82F]]],
                                           ["phags-pa", [[0xA840, 0xA87F]]],
                                           ["saurashtra", [[0xA880, 0xA8DF]]],
                                           ["devanagari-ext",
                                            [[0xA8E0, 0xA8FF]]],
                                           ["kayah-li", [[0xA900, 0xA92F]]],
                                           ["rejang", [[0xA930, 0xA95F]]],
                                           ["javanese", [[0xA980, 0xA9DF]]],
                                           ["cham", [[0xAA00, 0xAA5F]]],
                                           ["myanmar-ext", [[0xAA60, 0xAA7F]]],
                                           ["tai-viet", [[0xAAB0, 0xAABF]]],
                                           ["meetei-mayek", [[0xABC0, 0xABFF]]],
                                           ["hangul-syllables",
                                            [[0xAC00, 0xD7AF]]],
                                           ["cjk-compat-ideographs",
                                            [[0xF900, 0xFAFF]]],
                                           ["alphabetic-presentation",
                                            [[0xFB00, 0xFB4F]]],
                                           ["arabic-presentation-a",
                                            [[0xFB50, 0xFDFF]]],
                                           ["variation-selectors",
                                            [[0xFE00, 0xFE0F]]],
                                           ["vertical-forms",
                                            [[0xFE10, 0xFE1F]]],
                                           ["combining-half-marks",
                                            [[0xFE20, 0xFE2F]]],
                                           ["cjk-compat-forms",
                                            [[0xFE30, 0xFE4F]]],
                                           ["small-form-variants",
                                            [[0xFE50, 0xFE6F]]],
                                           ["arabic-presentation-b",
                                            [[0xFE70, 0xFEFF]]],
                                           ["halfwidth-fullwidth",
                                            [[0xFF00, 0xFFEF]]],
                                           ["specials", [[0xFFF0, 0xFFFF]]],
                                           ["emoji", [[0x1F000, 0x1FAFF]]],
                                         ])

      class << self
        # Split +codepoints+ into [label, sorted_codepoints] groups.
        #
        # @param codepoints [Array<Integer>] the font's cmap codepoints
        # @param spec [true, Array<String>, String] true uses {BLOCKS};
        #   explicit strings/ranges each describe one subset block
        # @return [Array<Array(String, Array<Integer>)>]
        def groups(codepoints, spec)
          sorted = Array(codepoints).uniq.sort
          return custom_groups(sorted, Array(spec).map(&:to_s)) unless
            spec == true

          built_in_groups(sorted)
        end

        # Compact CSS unicode-range descriptor for +codepoints+:
        # "U+0041-005A, U+0061-007A".
        def compact(codepoints)
          ranges = runs(codepoints)
          ranges.map { |first, last| range_spec(first, last) }.join(", ")
        end

        # "U+0000-00FF,U+00E9" => [[0, 255], [233, 233]]
        # rubocop:disable-next Metrics/MethodLength
        def parse_ranges(value)
          value.to_s.split(/[,\s]+/).reject(&:empty?).map do |part|
            match = TOKEN.match(part)
            unless match
              raise InvalidOptionError,
                    "Invalid unicode range '#{part}'. " \
                    "Use e.g. U+0000-00FF,U+0100-024F."
            end

            first = match[1].to_i(16)
            last = match[2] ? match[2].to_i(16) : first
            if last < first
              raise InvalidOptionError,
                    "Invalid unicode range '#{part}': end is before start."
            end

            [first, last]
          end
        end

        private

        def built_in_groups(sorted)
          remaining = sorted
          groups = []
          BLOCKS.each do |key, ranges|
            matched, remaining = remaining.partition do |cp|
              covered?(cp, ranges)
            end
            groups << [key, matched] unless matched.empty?
          end
          groups << ["other", remaining] unless remaining.empty?
          groups
        end

        def custom_groups(sorted, specs)
          used = {}
          specs.filter_map do |spec|
            ranges = parse_ranges(spec)
            next if ranges.empty?

            matched = sorted.select { |cp| covered?(cp, ranges) }
            next if matched.empty?

            key = custom_key(ranges, used)
            used[key] = true
            [key, matched]
          end
        end

        def custom_key(ranges, used)
          first, last = ranges.first
          base = format("u%<first>04x-%<last>04x", first: first, last: last)
          key = base
          suffix = 1
          while used[key]
            suffix += 1
            key = "#{base}-#{suffix}"
          end
          key
        end

        def covered?(codepoint, ranges)
          ranges.any? { |first, last| codepoint.between?(first, last) }
        end

        def runs(codepoints)
          sorted = Array(codepoints).uniq.sort
          result = []
          sorted.each do |cp|
            if result.any? && cp == result.last[1] + 1
              result.last[1] = cp
            else
              result << [cp, cp]
            end
          end
          result
        end

        def range_spec(first, last)
          return hex(first) if first == last

          "#{hex(first)}-#{format('%04X', last)}"
        end

        def hex(codepoint)
          format("U+%04X", codepoint)
        end
      end
    end
  end
end
