module Fontist
  module Css
    # Reads the font-file metadata the CSS descriptors and unicode-range
    # subsetting need: the fvar axes of a variable font and the codepoints
    # mapped by cmap. Fontisan performs the parsing.
    class FontMetadata
      Axis = Struct.new(:tag, :min_value, :default_value, :max_value,
                        keyword_init: true)

      def initialize(path)
        @path = path
      end

      # @return [Array<Axis>] fvar axes sorted by tag; empty for static fonts
      def axes
        @axes ||= fvar_axes
      end

      def axis(tag)
        axes.find { |a| a.tag == tag }
      end

      # @return [Array<Integer>] sorted codepoints mapped by cmap
      def codepoints
        @codepoints ||= cmap_codepoints
      end

      private

      # The metadata load reads only the table directory and the names; the
      # fvar check is a directory lookup, so static fonts never pay for a
      # full parse.
      def metadata_font
        @metadata_font ||= FontOperations.guard("Reading font metadata") do
          Fontisan::FontLoader.load(
            @path, mode: Fontisan::LoadingModes::METADATA, lazy: true
          )
        end
      end

      def full_font
        @full_font ||= FontOperations.guard("Reading font metadata") do
          Fontisan::FontLoader.load(@path)
        end
      end

      # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
      def fvar_axes
        FontOperations.guard("Reading font metadata") do
          next [] unless metadata_font.has_table?("fvar")

          full_font.table("fvar").axes.map do |axis|
            Axis.new(
              tag: axis.axis_tag.to_s,
              min_value: axis.min_value.to_f,
              default_value: axis.default_value.to_f,
              max_value: axis.max_value.to_f,
            )
          end.sort_by(&:tag)
        end
      rescue FontOperations::Error
        # Non-subsetting CSS export predates font-file inspection and must
        # keep working for installed files Fontisan cannot parse; the
        # formula's declared weight/style then describe the face.
        []
      end

      def cmap_codepoints
        FontOperations.guard("Reading font metadata") do
          next [] unless metadata_font.has_table?("cmap")

          mappings = full_font.table("cmap").unicode_mappings
          mappings ? mappings.keys.sort : []
        end
      end
    end
  end
end
