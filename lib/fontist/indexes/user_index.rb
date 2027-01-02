module Fontist
  module Indexes
    # Index for fonts installed in the user font directory
    #
    # This index tracks all fonts installed in the user-specific font location
    # (platform-dependent, typically with /fontist subdirectory) using a
    # singleton pattern to ensure consistent state across the application.
    #
    # ## Responsibilities
    #
    # - Maintain index of all user location fonts
    # - Provide fast font lookups by name and style
    # - Auto-rebuild when font directories change
    # - Cache results for performance
    #
    # ## Index File
    #
    # Located at: ~/.fontist/user_index.default_family.yml
    #
    # ## Platform-Specific Paths Indexed
    #
    # - macOS: ~/Library/Fonts/fontist/**/*.{ttf,otf,ttc,otc}
    # - Linux: ~/.local/share/fonts/fontist/**/*.{ttf,otf,ttc,otc}
    # - Windows: %LOCALAPPDATA%/Microsoft/Windows/Fonts/fontist/**/*.{ttf,otf,ttc,otc}
    #
    # ## Usage
    #
    #   index = Fontist::Indexes::UserIndex.instance
    #   fonts = index.find("Arial", "Bold")
    #   index.add_font("/path/to/font.ttf")
    #   index.rebuild(verbose: true)
    class UserIndex < BaseFontCollectionIndex
      def self.snapshot_key
        :user
      end

      private

      # Returns the path to the user index file
      #
      # @return [Pathname] Path to user_index.default_family.yml
      def index_path
        Fontist.user_index_path
      end

      # Returns all font file paths in the user location
      #
      # Uses the same fresh scan as {Fontist::SystemFont.reload} (the user
      # location of {Fontist::InstallLocations::UserLocation}).
      #
      # @return [Array<String>] Array of font file paths
      def font_paths
        SystemFont.load_user_font_paths
      end
    end
  end
end
