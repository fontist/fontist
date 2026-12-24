require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor
# parses a font (fontist/fontist#643).
Fontist::RactorSupport.apply_third_party_shims! if defined?(Fontist::RactorSupport)

module Fontist
  # Turns `Fontisan.scan` rows into the font objects the indexes already
  # consume (`FontFile` for single fonts, a `FontFile` over the english-only
  # names for collection faces), so one batch scan can replace the per-path
  # `FontFile.from_path` / `CollectionFile.from_path` loads.
  #
  # Only rows that carry no error are usable; anything else is left to the
  # per-file path so its message stays byte-identical.
  module ScanRowFonts
    SINGLE_FORMATS = RactorSupport.deep_freeze(%w[ttf otf woff woff2])
    COLLECTION_FORMATS = RactorSupport.deep_freeze(%w[ttc otc])

    class << self
      def usable?(rows)
        return false if rows.nil? || rows.empty?

        if rows.first.collection?
          collection_usable?(rows)
        else
          single_usable?(rows)
        end
      end

      def file_font(row, path)
        report_validation(row)
        info = names_attributes(row.names)
        add_variable_metadata(info, row)
        info[:format] = format_for(path)
        FontFile.new(info)
      end

      def add_variable_metadata(info, row)
        if row.fvar? && info[:family_name]
          info[:variable_instances] =
            row.variable_instances.map do |instance|
              variable_instance_attributes(instance)
            end
        end
        info[:variable] = row.fvar?
      end

      def format_for(path)
        Fontisan::FontLoader.detect_format(path)&.to_s
      rescue StandardError
        "unknown"
      end

      def collection_face(row)
        FontFile.new(names_attributes(row.english_names))
      end

      def warn_file_extension(path, row)
        FontFile.check_extension_warning(path, row.collection?)
      end

      def warn_collection_extension(path)
        CollectionFile.send(:check_extension_warning, path)
      end

      private

      def collection_usable?(rows)
        COLLECTION_FORMATS.include?(rows.first.format) &&
          rows.all? { |row| collection_row_ok?(row) }
      end

      def single_usable?(rows)
        row = rows.first
        rows.size == 1 && SINGLE_FORMATS.include?(row.format) &&
          row.errors.font_file.nil? && !row.names.nil?
      end

      def names_attributes(names)
        return {} unless names

        {
          family_name: names.family_name,
          full_name: names.full_name,
          subfamily_name: names.subfamily_name,
          preferred_family: names.preferred_family,
          preferred_subfamily: names.preferred_subfamily,
          postscript_name: names.postscript_name,
        }
      end

      def variable_instance_attributes(instance)
        {
          family: instance.family,
          style: instance.style,
          full_name: instance.full_name,
        }
      end

      def collection_row_ok?(row)
        row.collection? && row.num_faces.to_i.positive? &&
          row.errors.collection_file.nil? &&
          row.errors.collection_member.nil?
      end

      def report_validation(row)
        validation = row.validation
        return if validation.nil? || validation.valid?

        name = File.basename(row.path)
        Fontist.ui.debug(
          "Font validation issues for #{name}: #{validation.error_summary}",
        )
      end
    end
  end
end
