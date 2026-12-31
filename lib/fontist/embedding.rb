module Fontist
  # Decodes the OpenType OS/2 fsType embedding bits into restriction labels
  # (fontist/fontist#218). Installable fonts have no restrictions.
  module Embedding
    RESTRICTED_LICENSE = 0x0002
    PREVIEW_PRINT = 0x0004
    EDITABLE = 0x0008
    NO_SUBSETTING = 0x0100
    BITMAP_ONLY = 0x0200

    class << self
      # @param fs_type [Integer, nil] OS/2 fsType
      # @return [Array<String>] restriction labels; empty when installable
      def restrictions(fs_type)
        value = fs_type.to_i
        return [] if value.zero?

        labels = []
        labels << Restrictions::RESTRICTED_LICENSE if bit?(value, RESTRICTED_LICENSE)
        labels << Restrictions::PREVIEW_PRINT if bit?(value, PREVIEW_PRINT)
        labels << Restrictions::EDITABLE if bit?(value, EDITABLE)
        labels << Restrictions::NO_SUBSETTING if bit?(value, NO_SUBSETTING)
        labels << Restrictions::BITMAP_ONLY if bit?(value, BITMAP_ONLY)
        labels
      end

      private

      def bit?(value, mask)
        (value & mask) != 0
      end
    end
  end
end
