require "fileutils"
require "tempfile"

module Fontist
  module Css
    # Builds a self-hosted CSS bundle from fonts already installed by
    # fontist: copied or converted font assets plus fonts.css with one
    # @font-face per face (or per unicode-range subset). No downloads or
    # installs happen here.
    class Local
      CSS_FORMATS = Fontist::RactorSupport.deep_freeze(
        {
          "woff2" => "woff2",
          "woff" => "woff",
          "ttf" => "truetype",
          "otf" => "opentype",
        },
      )
      FORMAT_PRIORITY = Fontist::RactorSupport.deep_freeze(
        %w[woff2 woff ttf otf],
      )
      # WOFF2 encoding stamps head.modified from the clock unless a
      # timestamp is supplied; a fixed value keeps exported assets
      # byte-identical across runs.
      DETERMINISTIC_TIMESTAMP = 0
      TTF_MAGIC = Fontist::RactorSupport.deep_freeze(
        ["\x00\x01\x00\x00".b, "true".b],
      )
      OTF_MAGIC = "OTTO".b.freeze

      Asset = Struct.new(:face, :source, :stem, :outputs, keyword_init: true)
      Output = Struct.new(:format, :path, :source, :convert,
                          keyword_init: true)
      # rubocop:disable-next Metrics/ParameterLists
      Entry = Struct.new(:asset, :descriptors, :outputs, :subset_key,
                         :subset_codepoints, :unicode_range, keyword_init: true)

      # rubocop:disable-next Metrics/ParameterLists
      def initialize(family, output_dir:, url_prefix: nil, styles: nil,
                     font_format: nil, unicode_ranges: nil)
        @family = family.to_s.strip
        @output_dir = output_dir.to_s
        @url_prefix = url_prefix.to_s
        @styles = styles
        @font_formats = requested_formats(font_format)
        @unicode_ranges = normalize_unicode_ranges(unicode_ranges)
      end

      # @return [String] path of the written fonts.css
      def call
        raise UnknownFamilyError, @family if @family.empty?

        entries = build_entries
        FileUtils.mkdir_p(@output_dir)
        entries.each { |entry| write_entry(entry) }
        css_path = File.join(@output_dir, "fonts.css")
        File.write(css_path, entries.map do |entry|
          font_face(entry)
        end.join("\n"))
        css_path
      end

      private

      # -- input validation -------------------------------------------------

      def requested_formats(value)
        formats = split_formats(value)
        return [] if formats.empty?

        formats.each { |format| validate_format!(format) }
        formats.uniq.sort_by do |format|
          FORMAT_PRIORITY.index(format) || FORMAT_PRIORITY.size
        end
      end

      def split_formats(value)
        Array(value).flat_map { |item| item.to_s.split(",") }
          .map { |item| item.strip.downcase }.reject(&:empty?)
      end

      def validate_format!(format)
        return if CSS_FORMATS.key?(format)

        raise InvalidOptionError,
              "Unsupported font format '#{format}'. " \
              "Use one of: #{CSS_FORMATS.keys.join(', ')}."
      end

      def normalize_unicode_ranges(value)
        case value
        when nil, false then nil
        when true then true
        when String then normalize_range_string(value)
        when Array then normalize_range_list(value)
        else
          raise InvalidOptionError,
                "unicode_ranges must be true, a range string or an array " \
                "of range strings."
        end
      end

      def normalize_range_string(value)
        value.strip.empty? ? nil : [value]
      end

      def normalize_range_list(value)
        items = value.map(&:to_s).reject { |item| item.strip.empty? }
        items.empty? ? nil : items
      end

      # -- installed font assets --------------------------------------------

      def installed_entries
        formulas = Formula.find_many(@family)
        raise UnknownFamilyError, @family if formulas.empty?

        faces = formulas.filter_map { |formula| selected_faces(formula) }
        raise UnknownFamilyError, @family if faces.empty?

        faces.each do |candidate|
          assets = locate(candidate)
          return assets unless assets.empty?
        end
        raise Errors::MissingFontError, @family
      end

      # Faces of this family in the formula, narrowed to --styles.
      def selected_faces(formula)
        faces = Styles.faces(formula).select { |f| family?(f.style) }
        return if faces.empty?

        requested = Styles.parse(@styles)
        return faces if requested.empty?

        Styles.verify(@family, faces, requested)
        faces.select { |f| requested.include?(f.tuple) }
      end

      def family?(style)
        name = style.preferred_family_name || style.family_name
        name.to_s.casecmp?(@family)
      end

      def locate(faces)
        faces.filter_map { |face| asset_for(face) }
      end

      def asset_for(face)
        formula_font = face.style.font.to_s
        return if formula_font.empty?

        stem = File.basename(formula_font, ".*")
        primary = primary_source(formula_font, stem)
        return unless primary

        targets = @font_formats.empty? ? [extension(primary)] : @font_formats
        outputs = targets.map { |format| output_spec(format, stem, primary) }
        Asset.new(face: face, source: primary,
                  stem: File.basename(primary, ".*"), outputs: outputs)
      end

      def primary_source(formula_font, stem)
        exact = installed_index[:files][File.basename(formula_font).downcase]
        exact || (installed_index[:stems][stem.downcase] || []).first
      end

      def output_spec(format, stem, primary)
        direct = installed_index[:files]["#{stem}.#{format}".downcase]
        return Output.new(format: format, source: direct, convert: false) if
          direct

        Output.new(format: format, source: primary,
                   convert: extension(primary) != format)
      end

      def extension(path)
        File.extname(path).delete(".").downcase
      end

      # A hash keyed by lowercase basename, so extension swaps match, plus
      # the same files grouped by stem.
      def installed_index
        @installed_index ||= begin
          files = installed_files
          stems = Hash.new { |hash, key| hash[key] = [] }
          files.each_value do |path|
            stems[File.basename(path, ".*").downcase] << path
          end
          stems.each_value(&:sort!)
          { files: files, stems: stems }
        end
      end

      def installed_files
        patterns = Utils.font_file_patterns(Fontist.fonts_path.join("**").to_s)
        patterns.flat_map { |p| Dir.glob(p) }.sort
          .to_h { |path| [File.basename(path).downcase, path] }
      end

      # -- entries (rules) and their assets ---------------------------------

      def build_entries
        assets = installed_entries
        metadata = {}
        assets.flat_map do |asset|
          descriptor_source = metadata[asset.source] ||=
            FontMetadata.new(asset.source)
          descriptors = Descriptors.new(descriptor_source, asset.face)
          entries_for(asset, descriptor_source, descriptors)
        end
      end

      def entries_for(asset, metadata, descriptors)
        if @unicode_ranges
          subset_entries(asset, metadata, descriptors)
        else
          [make_entry(asset, descriptors, nil, nil)]
        end
      end

      def subset_entries(asset, metadata, descriptors)
        groups = UnicodeRanges.groups(metadata.codepoints, @unicode_ranges)
        if groups.empty?
          raise Error,
                "No characters of '#{@family}' fall in the requested " \
                "unicode ranges."
        end

        groups.map do |key, codepoints|
          make_entry(asset, descriptors, key, codepoints)
        end
      end

      # rubocop:disable-next Metrics/MethodLength
      def make_entry(asset, descriptors, subset_key, codepoints)
        suffix = subset_key ? "-#{subset_key}" : ""
        outputs = asset.outputs.map do |spec|
          name = "#{asset.stem}#{suffix}.#{spec.format}"
          Output.new(format: spec.format,
                     path: File.join(@output_dir, name),
                     source: spec.source, convert: spec.convert)
        end
        range = subset_key ? UnicodeRanges.compact(codepoints) : nil
        Entry.new(asset: asset, descriptors: descriptors, outputs: outputs,
                  subset_key: subset_key, subset_codepoints: codepoints,
                  unicode_range: range)
      end

      # -- writing assets ---------------------------------------------------

      def write_entry(entry)
        if entry.subset_codepoints
          write_subset(entry)
        else
          entry.outputs.each { |output| write_plain(output) }
        end
      end

      def write_plain(output)
        return if same_path?(output.source, output.path)

        if output.convert
          FontOperations::Convert.call(output.source, output.format,
                                       output.path,
                                       timestamp: DETERMINISTIC_TIMESTAMP)
        else
          FileUtils.cp(output.source, output.path)
        end
      end

      def write_subset(entry)
        bytes = FontOperations::Subset.bytes(entry.asset.source,
                                             entry.subset_codepoints)
        entry.outputs.each do |output|
          if subset_matches?(bytes, output.format)
            File.binwrite(output.path, bytes)
          else
            convert_bytes(bytes, output.format, output.path)
          end
        end
      end

      def convert_bytes(bytes, target_format, output)
        suffix = bytes.start_with?(OTF_MAGIC) ? ".otf" : ".ttf"
        Tempfile.create(["fontist-css-subset-", suffix]) do |file|
          file.binmode
          file.write(bytes)
          file.close
          FontOperations::Convert.call(file.path, target_format, output,
                                       timestamp: DETERMINISTIC_TIMESTAMP)
        end
      end

      def subset_matches?(bytes, format)
        head = bytes.byteslice(0, 4)
        case format
        when "ttf" then TTF_MAGIC.include?(head)
        when "otf" then head == OTF_MAGIC
        else false
        end
      end

      def same_path?(first, second)
        File.expand_path(first) == File.expand_path(second)
      end

      # -- CSS rendering ----------------------------------------------------

      def font_face(entry)
        lines = [
          %(  font-family: "#{escape(@family)}";),
          "  src: #{src_for(entry)};",
          "  font-weight: #{entry.descriptors.weight};",
        ]
        stretch = entry.descriptors.stretch
        lines << "  font-stretch: #{stretch};" if stretch
        lines << "  font-style: #{entry.descriptors.style};"
        if entry.unicode_range
          lines << "  unicode-range: #{entry.unicode_range};"
        end
        "@font-face {\n#{lines.join("\n")}\n}\n"
      end

      def src_for(entry)
        entry.outputs.map { |output| src_item(output) }.join(", ")
      end

      def src_item(output)
        name = File.basename(output.path)
        url = escape(url_for(name))
        %(url("#{url}") format("#{css_format(output.format)}"))
      end

      def url_for(name)
        encoded = CGI.escape(name).gsub("+", "%20")
        prefix = @url_prefix.chomp("/")
        prefix.empty? ? encoded : "#{prefix}/#{encoded}"
      end

      def css_format(format)
        CSS_FORMATS.fetch(format.to_s.downcase) do
          raise InvalidOptionError,
                "Cannot describe font file format '#{format}' in CSS."
        end
      end

      def escape(text)
        text.to_s.gsub(/[\\"]/) { |c| "\\#{c}" }.gsub(/\r?\n/, "\\A ")
      end
    end
  end
end
