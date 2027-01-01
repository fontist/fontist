require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor
# parses a font (fontist/fontist#643).
Fontist::RactorSupport.apply_third_party_shims! if defined?(Fontist::RactorSupport)

module Fontist
  module Import
    module Files
      class CollectionFile
        class << self
          def from_path(path, name_prefix: nil, error_collector: nil)
            collection = build_collection(path,
                                          error_collector: error_collector)
            return nil unless collection

            new(collection, path, name_prefix)
          rescue StandardError => e
            # rubocop:disable Layout/LineLength
            Fontist.ui.debug("Failed to build collection from #{File.basename(path)}: #{e.message}")
            # rubocop:enable Layout/LineLength
            nil
          end

          private

          def build_collection(path, error_collector: nil)
            # Use FontLoader to properly detect and load any collection type
            # (TTC, OTC, dfont, etc.)
            Fontisan::FontLoader.load_collection(path)
          rescue StandardError => e
            # Collect error if collector provided, otherwise just debug log
            error_collector&.add(path, e.message, backtrace: e.backtrace)
            # rubocop:disable Layout/LineLength
            Fontist.ui.debug("Fontisan collection load failed for #{File.basename(path)}: #{e.message}")
            # rubocop:enable Layout/LineLength
            nil
          end
        end

        attr_reader :fonts

        def initialize(fontisan_collection, path, name_prefix = nil)
          @collection = fontisan_collection
          @path = path
          @name_prefix = name_prefix
          @fonts = extract_fonts
        end

        def filename
          # rubocop:disable Layout/LineLength
          # Use the exact filename from the archive - do NOT modify or standardize it
          # rubocop:enable Layout/LineLength
          File.basename(@path)
        end

        def source_filename
          # source_filename is only used when filename != original filename
          # Since we now use exact filename, this should always be nil
          nil
        end

        private

        def extract_fonts
          Array.new(@collection.num_fonts) do |index|
            extract_font_at(index)
          end.compact # Remove nil entries from failed extractions
        end

        # rubocop:disable Metrics/MethodLength
        def extract_font_at(index)
          # Load the font directly from the collection using Fontisan.
          # This avoids creating tempfiles and prevents Windows file locking issues.
          # A full load is needed for the v6 metadata tables (cmap, GSUB/GPOS,
          # color, fvar) in addition to the name/OS/2 tables.
          font = Fontisan::FontLoader.load(@path, font_index: index)

          # Build metadata directly from the Fontisan font object
          metadata = Fontist::Import::FontMetadataExtractor.new(@path)
            .build_metadata_from_font(font)

          # Create Otf::FontFile with pre-built metadata (no tempfile needed)
          # Use collection path as the "path" for reference, but metadata comes from the font
          Otf::FontFile.new(@path, name_prefix: @name_prefix,
                                   metadata: metadata)
        rescue StandardError => e
          # rubocop:disable Layout/LineLength
          Fontist.ui.debug("Failed to extract font at index #{index} from #{File.basename(@path)}: #{e.message}")
          # rubocop:enable Layout/LineLength
          nil
        end
        # rubocop:enable Metrics/MethodLength

        def hidden?(font_file)
          font_file.family_name.start_with?(".")
        end
      end
    end
  end
end
