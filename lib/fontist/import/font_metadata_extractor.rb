require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor
# parses a font (fontist/fontist#643).
Fontist::RactorSupport.apply_third_party_shims! if defined?(Fontist::RactorSupport)

module Fontist
  module Import
    class FontMetadataExtractor
      FEATURE_TAG_PATTERN = /\A[A-Za-z0-9]{4}\z/

      def initialize(path)
        @path = path
      end

      # Extract metadata from the font file at @path (face 0 for collections).
      # The font is fully loaded because the v6 metadata reads cmap, GSUB/GPOS,
      # color tables and fvar in addition to the name/OS/2 tables.
      def extract
        font = Fontisan::FontLoader.load(@path, font_index: 0)
        build_metadata_from_font(font)
      rescue StandardError => e
        raise Errors::FontExtractError,
              "Failed to extract metadata from #{@path}: #{e.message}"
      end

      # Build the importer metadata model from an already-loaded Fontisan
      # font object (the collection importer calls this per face).
      def build_metadata_from_font(font)
        name_table = safe_table(font, Fontisan::Constants::NAME_TAG)
        os2 = safe_table(font, Fontisan::Constants::OS2_TAG)
        safe_table(font, Fontisan::Constants::HEAD_TAG)

        v6 = v6_metadata(font, name_table, os2)

        Models::FontMetadata.new(
          family_name: name_table&.english_name(Fontisan::Tables::Name::FAMILY),
          subfamily_name: name_table&.english_name(Fontisan::Tables::Name::SUBFAMILY),
          full_name: name_table&.english_name(Fontisan::Tables::Name::FULL_NAME),
          postscript_name: name_table&.english_name(Fontisan::Tables::Name::POSTSCRIPT_NAME),
          preferred_family_name: name_table&.english_name(Fontisan::Tables::Name::PREFERRED_FAMILY),
          preferred_subfamily_name: name_table&.english_name(Fontisan::Tables::Name::PREFERRED_SUBFAMILY),
          version: clean_version(name_table&.english_name(Fontisan::Tables::Name::VERSION)),
          copyright: name_table&.english_name(Fontisan::Tables::Name::COPYRIGHT),
          description: name_table&.english_name(Fontisan::Tables::Name::LICENSE_DESCRIPTION),
          vendor_url: name_table&.english_name(Fontisan::Tables::Name::VENDOR_URL),
          license_url: name_table&.english_name(Fontisan::Tables::Name::LICENSE_URL),
          font_format: detect_font_format(font),
          is_variable: font.has_table?(Fontisan::Constants::FVAR_TAG),
          weight: os2&.us_weight_class&.to_i,
          embedding: embedding_restrictions(os2),
          **v6,
        )
      end

      private

      def embedding_restrictions(os2)
        list = Fontist::Embedding.restrictions(os2&.fs_type)
        list unless list.empty?
      end

      def detect_font_format(font)
        case font
        when Fontisan::TrueTypeFont
          "truetype"
        when Fontisan::OpenTypeFont
          "cff"
        else
          "unknown"
        end
      end

      def clean_version(version)
        return nil unless version

        version.to_s.gsub(/^Version\s+/i, "")
      end

      # ---- formula v6 metadata (fontist/formulas#364) -------------------

      def v6_metadata(font, name_table, os2)
        {
          unicode: unicode_metadata(font),
          opentype_features: opentype_features(font),
          color_formats: color_formats(font),
          axes: axes_metadata(font, name_table),
          named_instances: named_instances_metadata(font, name_table),
          fs_type: fs_type(os2),
        }.compact
      end

      def safe_table(font, tag)
        return nil unless font.has_table?(tag)

        font.table(tag)
      rescue StandardError
        nil
      end

      def unicode_metadata(font)
        cmap = safe_table(font, "cmap")
        mappings = cmap&.respond_to?(:unicode_mappings) ? cmap.unicode_mappings : nil
        codepoints = if mappings
                       mappings.keys.select do |cp|
                         cp.is_a?(Integer) && cp >= 0
                       end
                         .uniq.sort
                     else
                       []
                     end
        return nil if codepoints.empty?

        Fontist::UnicodeCoverage.new(
          total_codepoints: codepoints.size,
          ranges: coalesce_unicode_ranges(codepoints),
        )
      end

      def coalesce_unicode_ranges(codepoints)
        ranges = []
        codepoints.each do |cp|
          if ranges.any? && cp == ranges.last[1] + 1
            ranges.last[1] = cp
          elsif ranges.any? && cp <= ranges.last[1]
            next
          else
            ranges << [cp, cp]
          end
        end
        ranges.map { |first, last| format_unicode_range(first, last) }
      end

      def format_unicode_range(first, last)
        if first == last
          format("U+%04X", first)
        else
          format("U+%04X-%04X", first, last)
        end
      end

      def opentype_features(font)
        tags = []
        %w[GSUB GPOS].each do |tag|
          table = safe_table(font, tag)
          next unless table.respond_to?(:features)

          Array(table.features).each do |feature|
            value = (feature.respond_to?(:tag) ? feature.tag : feature).to_s
            tags << value if FEATURE_TAG_PATTERN.match?(value)
          end
        end
        tags = tags.uniq.sort
        tags.empty? ? nil : tags
      end

      def color_formats(font)
        formats = []
        if (colr = safe_table(font, "COLR"))
          version = colr.respond_to?(:version) ? colr.version : nil
          formats << (version.to_i == 1 ? "colr_v1" : "colr_v0")
        end
        formats << "cpal" if font.has_table?("CPAL")
        formats << "svg" if font.has_table?("SVG ")
        formats << "cbdt" if font.has_table?("CBDT") || font.has_table?("CBLC")
        formats << "sbix" if font.has_table?("sbix")
        formats.empty? ? nil : formats
      end

      def axes_metadata(font, name_table)
        fvar = safe_table(font, "fvar")
        return nil unless fvar

        axes = Array(fvar.axes).map do |axis|
          Fontist::VariationAxis.new(
            tag: axis.axis_tag.to_s,
            name: name_by_id(name_table, axis.axis_name_id),
            min: axis.min_value.to_f,
            default: axis.default_value.to_f,
            max: axis.max_value.to_f,
          )
        end
        axes.empty? ? nil : axes
      end

      def named_instances_metadata(font, name_table)
        fvar = safe_table(font, "fvar")
        return nil unless fvar

        axis_tags = Array(fvar.axes).map { |axis| axis.axis_tag.to_s }
        instances = Array(fvar.instances).filter_map do |instance|
          next unless instance.is_a?(Hash)

          postscript_name = name_by_id(name_table,
                                       instance[:postscript_name_id])
          name = name_by_id(name_table, instance[:name_id])
          name = postscript_name if name.nil? || name.empty?
          next if name.nil? || name.empty?

          coordinates = {}
          Array(instance[:coordinates]).each_with_index do |value, index|
            tag = axis_tags[index]
            coordinates[tag] = value.to_f if tag && !value.nil?
          end

          Fontist::NamedInstance.new(
            name: name,
            postscript_name: postscript_name,
            coordinates: coordinates,
          )
        end
        instances.empty? ? nil : instances
      end

      def name_by_id(name_table, name_id)
        return nil unless name_table && !name_id.nil?

        id = name_id.respond_to?(:to_i) ? name_id.to_i : nil
        return nil unless id && id.positive?

        value = name_table.english_name(id)
        value.nil? || value.empty? ? nil : value
      rescue StandardError
        nil
      end

      def fs_type(os2)
        return nil unless os2&.respond_to?(:fs_type)

        value = os2.fs_type
        value.nil? ? nil : value.to_i
      end
    end
  end
end
