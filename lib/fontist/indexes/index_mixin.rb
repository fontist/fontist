require "json"

module Fontist
  module Indexes
    autoload :LookupIndex, "#{__dir__}/lookup_index"

    # IndexMixin provides common functionality for font index classes.
    #
    # == Performance Optimization (Tech Debt)
    #
    # This module uses a temporary Hash-based lookup cache during index building
    # to avoid O(n²) performance when adding many entries. This is a workaround
    # for Lutaml::Model::Collection's Array-based storage.
    #
    # === The Problem
    #
    # Lutaml::Model::Collection stores entries as an Array, which provides O(n)
    # lookup when searching for existing keys. When building an index with
    # thousands of entries, this creates O(n²) behavior:
    #
    # - 8867 font styles × average 2670 comparisons = ~23.6 million comparisons
    # - Index building: ~26 seconds with Array lookup
    #
    # === The Workaround
    #
    # During `build` and `build_with_formulas`, we maintain a temporary
    # `@index_build_cache` Hash that provides O(1) lookups. After building,
    # the cache is cleared.
    #
    # - Index building with Hash lookup: ~0.08 seconds
    # - Speedup: 325× faster
    #
    # === The Proper Fix
    #
    # This tech debt should be resolved by enhancing Lutaml::Model::Collection
    # to support efficient key-based lookups. See the reproduction script at:
    # `dev/lutaml_model_collection_lookup_benchmark.rb`
    #
    # Related issue: https://github.com/lutaml/lutaml-model/issues/XXX
    #
    module IndexMixin
      def self.included(base)
        base.extend(ClassMethods)
      end

      module ClassMethods
        def from_file(file_path = path)
          Fontist.ui.debug("Index: #{file_path}")

          Fontist.formulas_repo_path_exists!

          rebuild unless File.exist?(file_path)

          file_content = File.read(file_path).strip

          # Return empty collection for empty index files
          return new if file_content.empty? || file_content == "---"

          # Parsing the index YAML costs hundreds of milliseconds and
          # happens on every font lookup, so the parsed instance is
          # memoized (mtime-validated) and shared between callers
          Fontist::FromFileCache.memoize(file_path) { from_yaml(file_content) }
        end

        def rebuild
          Fontist::RactorSupport.assert_main_ractor!("Font index rebuild")
          # puts "Rebuilding index..."
          new.build
        end

        def rebuild_with_formulas(formulas)
          Fontist::RactorSupport.assert_main_ractor!("Font index rebuild")
          new.build_with_formulas(formulas)
        end

        def reset_cache
          Fontist::RactorSupport.assert_main_ractor!("Font index reset")
          # Drop the memoized parsed instance along with the index file,
          # to force a fresh parse on next access
          Fontist::FromFileCache.clear
          reset_sidecar_cache

          # Delete the index file and its lookup sidecar to force a
          # rebuild on next access. This is important for tests to
          # ensure clean state
          FileUtils.rm_f(path)
          FileUtils.rm_f("#{path}.json")
        end

        # Read-only lookups over the sidecar JSON beside the index
        # file, which skips binding every entry into model objects. The
        # sidecar is (re)written whenever the index file is written,
        # and regenerated here when it is missing or stale.
        def lookup_index
          entries_hash = sidecar_entries || rebuild_sidecar_entries
          normalizer = new.method(:normalize_key)
          LookupIndex.new(entries_hash, normalizer: normalizer)
        end

        def sidecar_entries
          sidecar_path = "#{path}.json"
          return unless File.exist?(sidecar_path)
          return if sidecar_stale?(sidecar_path)

          entries = cached_sidecar_entries(sidecar_path)
          return entries if entries

          parse_sidecar_entries(sidecar_path)
        rescue Fontist::JSON::ParseError, TypeError
          nil
        end

        def rebuild_sidecar_entries
          if RactorSupport.non_main_ractor?
            raise Context::NotPublishedError.new(sidecar_rebuild_hint)
          end

          entries_hash = from_file(path).entries_hash
          File.write("#{path}.json",
                     Fontist::JSON.dump("entries" => entries_hash))
          entries_hash
        end

        private

        # Writing the sidecar is a process-wide side effect the boot phase
        # owns (fontist/fontist#643).
        def sidecar_rebuild_hint
          "the formula lookup sidecar #{path}.json " \
            "(run `fontist update`, then publish again)"
        end

        def sidecar_stale?(sidecar_path)
          File.exist?(path) && File.mtime(sidecar_path) < File.mtime(path)
        end

        def cached_sidecar_entries(sidecar_path)
          mtime = File.mtime(sidecar_path)
          entry = nil
          sidecar_cache_mutex.synchronize do
            entry = sidecar_cache[sidecar_path]
          end
          entry[:entries] if entry&.fetch(:mtime, nil) == mtime
        end

        # Parsing the sidecar costs tens of milliseconds per call and
        # lookups re-enter many times per operation (every printed font
        # path consults the filename sidecar), so parsed entries are
        # memoized per sidecar mtime and shared between callers; treat
        # as read-only
        def parse_sidecar_entries(sidecar_path)
          mtime = File.mtime(sidecar_path)
          entries = Fontist::JSON.parse(File.read(sidecar_path))["entries"]

          sidecar_cache_mutex.synchronize do
            sidecar_cache[sidecar_path] = { mtime: mtime, entries: entries }
          end

          entries
        end

        # Per-Ractor cache of parsed sidecar entries, invalidated by
        # sidecar mtime so `fontist update` rewrites are picked up
        def sidecar_cache
          Fontist.context.local_fetch(:index_sidecar_cache) { {} }
        end

        def sidecar_cache_mutex
          Fontist.context.local_fetch(:index_sidecar_cache_mutex) { Mutex.new }
        end

        def reset_sidecar_cache
          Fontist.context.local_delete(:index_sidecar_cache)
        end
      end

      # Build index by loading all formulas from disk.
      # Uses Hash-based cache for O(1) lookups during building.
      def build
        with_index_build_cache do
          Formula.all.each do |formula|
            add_formula(formula)
          end
        end

        to_file

        self
      end

      # Build index from pre-loaded formulas.
      # Uses Hash-based cache for O(1) lookups during building.
      #
      # This is the preferred method when formulas are already loaded,
      # as it avoids re-loading from disk.
      def build_with_formulas(formulas)
        with_index_build_cache do
          formulas.each do |formula|
            add_formula(formula)
          end
        end

        to_file

        self
      end

      def add_formula(formula)
        # Accept FormulaV4, FormulaV5, or any object that responds to all_fonts
        unless formula.respond_to?(:all_fonts) && formula.respond_to?(:path)
          raise ArgumentError,
                "Expected formula-like object, got #{formula.class}"
        end

        formula.all_fonts.each do |font|
          font.styles.each do |style|
            add_index_formula(style, formula.path)
          end
        end

        entries
      end

      def index_key_for_style(_style)
        raise NotImplementedError,
              "index_key_for_style(style) must be implemented"
      end

      # Add a font style to the index with O(1) or O(n) lookup.
      #
      # Uses `@index_build_cache` Hash for O(1) lookup during building,
      # falling back to O(n) Array lookup for incremental updates.
      def add_index_formula(style, formula_path)
        key = prepare_index_key(style)
        paths = prepare_formula_paths(formula_path)

        return if merge_existing_entry?(key, paths)

        create_and_add_entry(key, paths)
      end

      def load_formulas(key)
        index_formulas(key).flat_map(&:to_full)
      end

      def load_index_formulas(key)
        index_formulas(key)
      end

      def to_file(file_path = self.class.path)
        # Use default path if file_path is nil
        file_path = self.class.path if file_path.nil?
        # puts "Writing index to #{file_path}"

        FileUtils.mkdir_p(File.dirname(file_path))
        File.write(file_path, to_yaml)
        write_lookup_sidecar(file_path)
      end

      def write_lookup_sidecar(file_path)
        File.write("#{file_path}.json",
                   Fontist::JSON.dump("entries" => entries_hash))
      end

      # key -> formula paths, in the sidecar's JSON-friendly shape
      def entries_hash
        Array(entries).to_h do |entry|
          [normalize_key(entry.key), entry.formula_path]
        end
      end

      private

      # Yields with a Hash-based lookup cache for O(1) key lookups.
      #
      # This is a performance optimization to avoid O(n²) behavior
      # when building indexes with thousands of entries.
      #
      # @yield [void] Block to execute with cache enabled
      # @return [void]
      def with_index_build_cache
        @index_build_cache = {}
        yield
      ensure
        @index_build_cache = nil
      end

      def prepare_index_key(style)
        key = index_key_for_style(style)
        raise if key.nil? || key.empty?

        normalize_key(key)
      end

      def prepare_formula_paths(formula_path)
        Array(formula_path).map { |p| relative_formula_path(p) }
      end

      # Attempt to merge paths into existing entry.
      # Returns true if merged, false if no existing entry found.
      def merge_existing_entry?(key, paths)
        existing = find_existing_entry(key)
        return false unless existing

        existing.formula_path.concat(paths).uniq!
        true
      end

      # Find existing entry using cache (O(1)) or array scan (O(n))
      def find_existing_entry(key)
        if @index_build_cache
          @index_build_cache[key]
        else
          index_formula(key)
        end
      end

      def create_and_add_entry(key, paths)
        entry = FormulaKeyToPath.new(key: key, formula_path: paths)
        entries << entry
        @entries_lookup_id = nil
        @index_build_cache[key] = entry if @index_build_cache
      end

      # O(1) key lookup over the entries; rebuilt whenever the entries
      # array identity changes (rebuilds parse fresh instances, and
      # in-place additions drop the cached hash)
      def entries_lookup
        entries_id = Array(entries).object_id
        if @entries_lookup_id != entries_id
          @entries_lookup_id = entries_id
          @entries_lookup = Array(entries)
            .group_by { |entry| normalize_key(entry.key) }
        end
        @entries_lookup
      end

      def index_formula(key)
        Array(entries).detect { |f| normalize_key(f.key) == normalize_key(key) }
      end

      def index_formulas(key)
        entries_lookup[normalize_key(key)] || []
      end

      def relative_formula_path(path)
        escaped = Regexp.escape("#{Fontist.formulas_path}/")
        path.sub(Regexp.new("^#{escaped}"), "")
      end
    end
  end
end
