module Fontist
  module Indexes
    # Base class for font collection indexes
    #
    # Provides common functionality for managing font indexes using
    # SystemIndexFontCollection with different path loaders.
    #
    # Subclasses must implement:
    # - index_path: Returns the path where the index file should be stored
    # - font_paths: Returns an array of font file paths to index
    #
    # ## One instance per Ractor
    #
    # The index instance is stored per Ractor (fontist/fontist#643): Ruby's
    # Singleton keeps its instance in a class instance variable, which a
    # worker Ractor may not write. A worker's collection is the read-only
    # SnapshotCollection built from the state Fontist.publish_ractor_state!
    # published; the main Ractor's is the SystemIndexFontCollection on disk.
    class BaseFontCollectionIndex
      def self.instance
        Fontist.context.local_fetch([:font_collection_index, self]) { new }
      end

      # Class method to reset the singleton instance cache
      #
      # @return [void]
      def self.reset_cache
        instance.reset_cache
      end

      # The published snapshot's index name (:fontist, :user or :system) a
      # worker Ractor reads; nil means the subclass has no snapshot lane.
      def self.snapshot_key
        nil
      end

      def initialize
        # Don't initialize collection here - use lazy initialization via collection method
      end

      # Finds fonts by name and optional style
      #
      # @param font_name [String] Font family name
      # @param style [String, nil] Optional style (e.g., "Regular", "Bold")
      # @return [Array<SystemIndexFont>, nil] Found fonts or nil
      def find(font_name, style = nil)
        collection.find(font_name, style)
      end

      # Get the collection, initializing it lazily if nil
      #
      # Uses lazy initialization so that the collection is created with fresh
      # font_paths each time it's accessed after reset_cache.
      #
      # On cold start (no on-disk index file), eagerly build the index once
      # so that `fonts` reflects an authoritative scan. This lets callers in
      # read-only mode trust the cached `fonts` without re-running `build` on
      # every lookup.
      #
      # A worker Ractor never builds: it reads the published snapshot.
      #
      # @return [SystemIndexFontCollection, SnapshotCollection] The collection
      def collection
        @collection ||= build_collection
      end

      # Enable read-only mode for operations that don't need index rebuilding
      # This is used during manifest compilation to avoid expensive index checks
      #
      # @return [self] Returns self for chaining
      def read_only_mode
        collection.read_only_mode
        self
      end

      # Disable read-only mode, restoring normal index_changed? checks.
      #
      # @return [self] Returns self for chaining
      def disable_read_only_mode
        collection.disable_read_only_mode
        self
      end

      # Returns all fonts in the index
      #
      # @return [Array<SystemIndexFont>] All indexed fonts
      def fonts
        collection.fonts || []
      end

      # Checks if a font exists at the given path
      #
      # @param path [String] Full path to font file
      # @return [Boolean] true if font exists in index
      def font_exists?(path)
        return false if collection.fonts.nil?

        collection.fonts.any? { |f| f.path == path }
      end

      # Adds a font to the index
      #
      # Triggers index rebuild to ensure font is included
      #
      # @param path [String] Full path to installed font file
      # @return [void]
      def add_font(_path)
        Fontist::RactorSupport.assert_main_ractor!("Font index update")

        # The font lands in a directory covered by font_paths, so any
        # memoized scan must be invalidated before the forced rebuild,
        # or the rebuild would miss the new font
        reset_scan_cache

        # Reset verification flag to force re-check
        collection.reset_verification!

        # Force rebuild to include new font
        collection.build(forced: true, verbose: false)
      end

      # Removes a font from the index
      #
      # Updates index file immediately
      #
      # @param path [String] Full path to font file to remove
      # @return [void]
      def remove_font(path)
        Fontist::RactorSupport.assert_main_ractor!("Font index update")
        reset_scan_cache
        return if collection.fonts.nil?

        collection.fonts.delete_if { |f| f.path == path }
        collection.invalidate_lookups!
        collection.to_file(index_path)
      end

      # Rebuilds the entire index
      #
      # Scans all font directories and updates the index file
      #
      # @param verbose [Boolean] Show detailed progress information
      # @return [void]
      def rebuild(verbose: false)
        Fontist::RactorSupport.assert_main_ractor!("Font index rebuild")

        # A rebuild is an explicit request for a fresh scan, so any
        # memoized font_paths must be dropped first
        reset_scan_cache

        collection.rebuild(verbose: verbose)
      end

      # Re-scan after an external font change (e.g. {Fontist::SystemFont.reload},
      # fontist/fontist#711): drop the memoized scan and rebuild a collection
      # that has already been loaded, so unchanged files keep their parsed
      # entries and only added/changed files are parsed. A collection not yet
      # loaded builds lazily from fresh paths on next access.
      def refresh!
        Fontist::RactorSupport.assert_main_ractor!("Font index refresh")
        reset_scan_cache
        current = @collection
        return self unless current

        current.reset_verification!
        current.build(forced: true, verbose: false)
        self
      end

      # Resets the singleton instance cache
      #
      # Sets @collection to nil so that it will be re-initialized with fresh
      # font_paths on next access via the collection method
      #
      # @return [void]
      def reset_cache
        @collection = nil
      end

      private

      # The collection behind this index: the published snapshot in a worker
      # Ractor, the index file (built once on a cold start) in the main
      # Ractor.
      def build_collection
        key = self.class.snapshot_key
        if key && Fontist.context.read_only?
          return SnapshotCollection.new(Fontist.context.index_entries(key))
        end

        SystemIndexFontCollection.from_file(
          path: index_path,
          paths_loader: -> { font_paths },
        ).tap do |coll|
          coll.build unless File.exist?(index_path)
        end
      end

      # Invalidates any memoized font_paths scan, called when fonts are
      # written to or removed from directories covered by this index.
      # Subclasses whose font_paths is memoized must override this.
      def reset_scan_cache; end

      # Returns the path to the index file
      #
      # Must be implemented by subclasses
      #
      # @return [String, Pathname] Path to index file
      def index_path
        raise NotImplementedError, "#{self.class} must implement #index_path"
      end

      # Returns all font file paths to be indexed
      #
      # Must be implemented by subclasses
      #
      # @return [Array<String>] Array of font file paths
      def font_paths
        raise NotImplementedError, "#{self.class} must implement #font_paths"
      end
    end
  end
end
