module Fontist
  # TODO: This is actually a SystemIndex font entry
  class SystemFont < Lutaml::Model::Serializable
    # Per-Ractor memo keys (fontist/fontist#643): the scans and the
    # find_styles cache are context information — they live in the Ractor
    # that derived them, never in a class instance variable.
    FIND_STYLES_CACHE = :"system_font.find_styles_cache"
    FIND_STYLES_ENABLED = :"system_font.find_styles_cache_enabled"
    # Per-context state of the incremental installed-font reload
    # (fontist/fontist#711): the catalog holding the tracked stamps.
    RELOAD_CATALOG = :"system_font.reload_catalog"

    def self.font_paths(context: nil)
      Fontist.with_context(context) do
        paths = system_font_paths + fontist_font_paths
        # Platform-listed files are folded into system_font_paths; when the
        # opt-in is on, also drop a platform file that folder scanning found
        # through the fontist folder. Off by default: unchanged behavior.
        if Fontist.platform_fonts?
          Fontist::Discovery.dedup_paths(paths)
        else
          paths
        end
      end
    end

    # The system font paths: the published context's in a worker Ractor (no
    # directory glob there), the memoized scan in the main Ractor. The scan
    # is memoized because index rebuilds (`index_changed?` checks and
    # collection updates) call this repeatedly, and each call re-globs every
    # system font directory; on a document compile the rescans dominated CPU
    # time. Invalidate through `reset_system_font_paths_cache`.
    def self.system_font_paths(context: nil)
      Fontist.with_context(context) do
        Fontist.context.read_only(:system_font_paths) { load_system_font_paths }
      end
    end

    # This detects the system font files on the system from the configuration
    # file. When platform font listing is enabled
    # (`Fontist.platform_fonts = true` / `FONTIST_PLATFORM_FONTS=1`), the
    # platform service's files (CoreText on macOS, DirectWrite/GDI/registry on
    # Windows) are appended, deduplicated against the folder-scanned paths
    # and sorted; off by default, so existing callers are unchanged.
    def self.load_system_font_paths
      paths = system_font_folder_paths
      return paths unless Fontist.platform_fonts?

      Fontist::Discovery.append_platform_files(paths)
    end

    # The system font folders' files from the configuration file only (no
    # platform listing): the folder-scanned system source.
    def self.system_font_folder_paths
      os = Fontist::Utils::System.user_os.to_s
      templates = system_config["system"][os]["paths"]
      patterns = expand_paths(templates)

      Dir.glob(patterns)
      # File::FNM_CASEFOLD is officially ignored -- see https://ruby-doc.org/core-3.1.1/Dir.html#method-c-glob
      # "Case sensitivity depends on your system"
    end

    def self.system_config
      YAML.load_file(Fontist.system_file_path)
    end

    def self.reset_system_font_paths_cache
      Fontist.context.local_delete(:system_font_paths)
    end

    def self.expand_paths(paths)
      paths.map do |path|
        require "etc"
        passwd = Etc.getpwuid
        username = passwd ? passwd.name : Etc.getlogin

        username ? path.gsub("{username}", username) : path
      end
    end

    def self.fontist_font_paths(context: nil)
      Fontist.with_context(context) do
        Fontist.context.read_only(:fontist_font_paths) do
          load_fontist_font_paths
        end
      end
    end

    # A fresh scan of the Fontist-managed font files (no memo).
    def self.load_fontist_font_paths
      patterns = Fontist::Utils.font_file_patterns(
        Fontist.fonts_path.join("**").to_s,
      )
      patterns.flat_map { |pattern| Dir.glob(pattern) }
    end

    # A fresh scan of the user-location font files (same source as
    # Fontist::Indexes::UserIndex).
    def self.load_user_font_paths
      location = Fontist::InstallLocations::UserLocation.new(nil)
      base = location.base_path
      patterns = Fontist::Utils.font_file_patterns(base.join("**").to_s)
      patterns.flat_map { |pattern| Dir.glob(pattern) }
    rescue StandardError => e
      Fontist.ui.debug("Error scanning user font paths: #{e.message}")
      []
    end

    def self.reset_fontist_font_paths_cache
      Fontist.context.local_delete(:fontist_font_paths)
    end

    def self.reset_font_paths_cache
      reset_system_font_paths_cache
      reset_fontist_font_paths_cache
      reset_find_styles_cache
    end

    # Enable caching mode for find_styles lookups
    # This caches results during a single operation (e.g., manifest compilation)
    # to avoid repeated index lookups
    def self.enable_find_styles_cache
      Fontist.context.local_fetch(FIND_STYLES_CACHE) { {} }
      Fontist.context.local_set(FIND_STYLES_ENABLED, true)
    end

    # Disable caching mode and clear the cache
    def self.disable_find_styles_cache
      Fontist.context.local_delete(FIND_STYLES_CACHE)
      Fontist.context.local_set(FIND_STYLES_ENABLED, false)
    end

    # Reset the find styles cache
    def self.reset_find_styles_cache
      Fontist.context.local_delete(FIND_STYLES_CACHE)
    end

    # Cuts whose typographic family (name ID 16) is the requested family.
    # The v5 Google formulas declare each named instance as its own family
    # ("Source Sans 3 SemiBold"), which the default family bucket does not
    # reach; a locate request for the family wants them (fontist/fontist#591).
    def self.typographic_family_cuts(font, style = nil)
      [Fontist::Indexes::FontistIndex.instance,
       Fontist::Indexes::UserIndex.instance,
       Fontist::Indexes::SystemIndex.instance].flat_map do |index|
        index.fonts.select do |entry|
          entry.preferred_family_name&.casecmp?(font.to_s) &&
            (style.nil? || entry.type&.casecmp?(style.to_s))
        end
      end
    rescue StandardError
      []
    end

    # Cuts whose RIBBI family extends the requested one by a pure weight
    # name: a width-combined family's weight instances carry the width-less
    # typographic family ("Noto Sans"), so a "Noto Sans Condensed" lookup
    # reaches its Light cut only through the cut's own family ("Noto Sans
    # Condensed Light") — the same shape the installer's named-instance
    # selection matches (fontist/fontist#607). A suffix that names more
    # than a weight ("Condensed Light") belongs to another family's tree
    # and does not join the plain one: the distinct style labels are what
    # keep manifests unambiguous.
    def self.sibling_family_cuts(font, style = nil)
      prefix = "#{font} ".downcase
      [Fontist::Indexes::FontistIndex.instance,
       Fontist::Indexes::UserIndex.instance,
       Fontist::Indexes::SystemIndex.instance].flat_map do |index|
        index.fonts.select do |entry|
          down = entry.family_name.to_s.downcase
          suffix = down.start_with?(prefix) ? down[prefix.length..] : nil
          Fontist::Weights.pure_weight_name?(suffix) &&
            (style.nil? || entry.type&.casecmp?(style.to_s))
        end
      end
    rescue StandardError
      []
    end

    # Incrementally reload installed-font discovery (fontist/fontist#711):
    # rescan the system, Fontist-managed and user-location font sources,
    # compare each file's stamp (length and modification time) with the last
    # reload, and return the added/changed/removed delta as a
    # {Fontist::FontReload} (mirrors fontist-rs `FontCatalog::refresh`). The
    # first call is the baseline: every discovered file is reported as added.
    # Any non-empty delta invalidates the loaded system, fontist and user font
    # index collections, the `find_styles` cache and the Fontconfig cache
    # (when configured), so long-lived processes observe newly installed or
    # removed fonts without restarting or rebuilding every index from scratch.
    #
    # `platform: true` additionally tracks the platform font service's files
    # (CoreText on macOS, DirectWrite/GDI/registry on Windows); when nil
    # (the default) {Fontist.platform_fonts?} decides. Requires the live
    # main-Ractor context (workers read a published snapshot).
    def self.reload(platform: nil)
      Fontist::RactorSupport.assert_main_ractor!("Font reload")
      if Fontist.context.read_only?
        raise Fontist::Errors::GeneralError,
              "SystemFont.reload requires the live main-Ractor context"
      end

      enabled = platform.nil? ? Fontist.platform_fonts? : platform == true
      sort_paths = lambda do |paths|
        paths.map(&:to_s).sort_by do |path|
          Fontist::Discovery.catalog_sort_key(path)
        end
      end
      folder_paths = sort_paths.call(system_font_folder_paths) +
        sort_paths.call(load_fontist_font_paths) +
        sort_paths.call(load_user_font_paths)

      context = Fontist.context
      catalog = context.local_fetch(RELOAD_CATALOG) do
        Fontist::Discovery::Catalog.new
      end
      catalog.source_dirs = []
      catalog.source_files = folder_paths
      catalog.set_platform_listing(enabled)
      reload = catalog.refresh

      invalidate_reload_caches! unless reload.empty?
      reload
    end

    # Forget the incremental reload baseline (the next {.reload} reports every
    # discovered file as added again).
    def self.reset_reload_state!
      Fontist.context.local_delete(RELOAD_CATALOG)
    end

    # The generation of the last {.reload} in this context (0 before any
    # reload).
    def self.reload_generation
      catalog = Fontist.context.local_get(RELOAD_CATALOG)
      catalog ? catalog.generation : 0
    end

    def self.invalidate_reload_caches!
      reset_font_paths_cache
      Fontist::Indexes::FontistIndex.instance.refresh!
      Fontist::Indexes::UserIndex.instance.refresh!
      Fontist::Indexes::SystemIndex.instance.refresh!
      Fontist::SystemIndex.refresh_cached!
      Fontist::SystemIndex.reset_cache
      Fontist::Fontconfig.invalidate_cache!
    end
    private_class_method :invalidate_reload_caches!

    def self.find(font, context: nil)
      Fontist.with_context(context) do
        styles = find_styles(font)
        return unless styles

        styles.map(&:path)
      end
    end

    # This returns a SystemIndexEntry
    def self.find_styles(font, style = nil, context: nil)
      Fontist.with_context(context) do
        # Check cache first if enabled
        cache_key = "#{font}:#{style}"
        if find_styles_cache_enabled?
          cached = find_styles_cache[cache_key]
          next cached.dup if cached
        end

        # Search across all three indexes
        results = []

        # Search fontist-managed fonts
        fontist_fonts =
          Fontist::Indexes::FontistIndex.instance.find(font, style)
        results.concat(fontist_fonts) if fontist_fonts

        # Search user location fonts
        user_fonts = Fontist::Indexes::UserIndex.instance.find(font, style)
        results.concat(user_fonts) if user_fonts

        # Search system fonts
        system_fonts = Fontist::Indexes::SystemIndex.instance.find(font, style)
        results.concat(system_fonts) if system_fonts

        # Remove duplicates by path and return
        next nil if results.empty?

        results = results.uniq { |entry| [entry.path, entry.collection_index] }

        # Cache the result if caching is enabled
        find_styles_cache[cache_key] = results.dup if find_styles_cache_enabled?

        results
      end
    end

    def self.find_styles_cache_enabled?
      Fontist.context.local_get(FIND_STYLES_ENABLED) == true
    end

    def self.find_styles_cache
      Fontist.context.local_fetch(FIND_STYLES_CACHE) { {} }
    end
    private_class_method :find_styles_cache
  end
end
