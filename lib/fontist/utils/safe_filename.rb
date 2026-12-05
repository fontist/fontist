module Fontist
  module Utils
    # Filesystems cap a file name at 255 bytes, and Google serves some
    # variable instances under longer names (roboto_flex: 263). The file
    # the gem writes and every name it compares against that file must go
    # through the same cut, or the resource lookup misses the URL
    # (fontist/fontist#586).
    module SafeFilename
      MAX_LENGTH = 255

      def self.truncate(filename)
        return filename unless filename.length > MAX_LENGTH

        ext = File.extname(filename)
        "#{filename.slice(0, MAX_LENGTH - ext.length)}#{ext}"
      end
    end
  end
end
