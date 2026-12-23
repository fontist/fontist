module Fontist
  module Indexes
    # The read-only collection a worker Ractor uses for an installed-font
    # index: its entries come from the snapshot published by
    # Fontist.publish_ractor_state!, so a lookup neither parses an index
    # file nor rebuilds one (fontist/fontist#643). The entry type answers
    # the readers the lookup paths use on SystemIndexFont.
    class SnapshotCollection
      Entry = Struct.new(:path, :full_name, :family_name, :type,
                         :preferred_family_name, :preferred_subfamily_name,
                         :collection_index, :variable_font, :variable_axes,
                         :format, keyword_init: true) do
        alias subfamily type

        def variable_font?
          !!variable_font
        end
      end

      attr_reader :fonts

      # @param rows [Array<Hash>] the published index entries
      def initialize(rows)
        @fonts = Array(rows).map { |row| Entry.new(**row) }
        @by_family = @fonts.group_by { |entry| entry.family_name&.downcase }
      end

      # The entries of +font+'s family bucket, narrowed to +style+ and the
      # format constraints, like SystemIndexFontCollection#find.
      # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
      def find(font, style, format_spec: nil)
        bucket = @by_family[font.to_s.downcase] || []
        found = if style.nil?
                  bucket
                else
                  bucket.select { |entry| entry.type&.casecmp?(style) }
                end

        if format_spec&.has_constraints? && found
          found = FormatMatcher.new(format_spec).filter_indexed_fonts(found)
        end

        found.empty? ? nil : found
      end

      # The main-Ractor collection's lookup-mode switches: a snapshot is
      # read-only by construction, so both are no-ops.
      def read_only_mode
        self
      end

      def disable_read_only_mode
        self
      end

      def reset_verification!
        self
      end

      def index
        @fonts
      end

      # Every mutation of a font index is a main-Ractor operation: a worker
      # sees the state the boot phase published.
      def build(*)
        raise Errors::GeneralError,
              "A font index cannot be built in a non-main Ractor. " \
              "Build it in the main Ractor and call " \
              "Fontist.publish_ractor_state! again."
      end

      alias rebuild build
      alias to_file build
      alias invalidate_lookups! reset_verification!
    end
  end
end
