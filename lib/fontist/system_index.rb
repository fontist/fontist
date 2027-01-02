require "paint"
require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor
# parses a font (fontist/fontist#643).
Fontist::RactorSupport.apply_third_party_shims! if defined?(Fontist::RactorSupport)

module Fontist
  # Statistics tracking for index building (thread-safe)
  class IndexStats
    attr_reader :cache_hits, :cache_misses, :total_fonts, :start_time,
                :parsed_fonts, :skipped_fonts, :errors, :validation_failures

    def initialize
      @cache_hits = 0
      @cache_misses = 0
      @total_fonts = 0
      @parsed_fonts = 0
      @skipped_fonts = 0
      @errors = 0
      @validation_failures = 0
      @start_time = Time.now
      @mutex = Mutex.new
    end

    def total_fonts=(value)
      @mutex.synchronize { @total_fonts = value }
    end

    def record_cache_hit
      @mutex.synchronize do
        @cache_hits += 1
        @skipped_fonts += 1
      end
    end

    def record_cache_miss
      @mutex.synchronize do
        @cache_misses += 1
        @parsed_fonts += 1
      end
    end

    def record_error
      @mutex.synchronize { @errors += 1 }
    end

    def record_validation_failure
      @mutex.synchronize do
        @validation_failures += 1
        @errors += 1
      end
    end

    def elapsed_time
      Time.now - @start_time
    end

    def avg_time_per_font
      return 0 if @parsed_fonts.zero?

      elapsed_time / @parsed_fonts
    end

    def cache_hit_rate
      return 0 if @total_fonts.zero?

      (@cache_hits.to_f / @total_fonts * 100).round(1)
    end

    def summary
      {
        total_time: elapsed_time.round(2),
        total_fonts: @total_fonts,
        parsed_fonts: @parsed_fonts,
        cached_fonts: @cache_hits,
        errors: @errors,
        validation_failures: @validation_failures,
        cache_hit_rate: "#{cache_hit_rate}%",
        avg_time_per_font: avg_time_per_font.round(4),
      }
    end

    def print_summary(verbose: false)
      return unless verbose

      s = summary
      puts "\n#{Paint['=' * 80, :cyan]}"
      puts Paint["Index Build Statistics:", :cyan, :bright]
      puts Paint["=" * 80, :cyan]
      puts "  Total time:          #{Paint[format('%.2f', s[:total_time]),
                                           :green]} seconds"
      puts "  Total fonts:         #{Paint[s[:total_fonts], :yellow]}"
      puts "  Parsed fonts:        #{Paint[s[:parsed_fonts], :yellow]}"
      puts "  Cached fonts:        #{Paint[s[:cached_fonts], :green]}"
      puts "  Cache hit rate:      #{Paint[s[:cache_hit_rate], :green]}"
      puts "  Errors:              #{Paint[s[:errors],
                                           s[:errors].zero? ? :green : :red]}"
      puts "  Validation failures: #{Paint[s[:validation_failures],
                                           s[:validation_failures].zero? ? :green : :yellow]}"
      puts "  Avg time per font:   #{Paint[format('%.4f', s[:avg_time_per_font]),
                                           :green]} seconds"
      puts Paint["=" * 80, :cyan]
    end
  end

  # {:path=>"/Library/Fonts/Arial Unicode.ttf",
  # :full_name=>"Arial Unicode MS",
  # :family_name=>"Arial Unicode MS",
  # :preferred_family_name=>"Arial",
  # :preferred_subfamily_name=>"Regular",
  # :subfamily=>"Regular"},
  class SystemIndexFont < Lutaml::Model::Serializable
    attribute :path, :string
    attribute :full_name, :string
    attribute :family_name, :string
    attribute :preferred_family_name, :string
    attribute :preferred_subfamily_name, :string
    attribute :subfamily, :string

    # Face position inside a font collection (.ttc/.otc): nil for a
    # single-face file. One path holds several faces, each with its own
    # OS/2 weight, so the face weight cannot be read from the path alone
    # (metanorma/metanorma-pdfa#134).
    attribute :collection_index, :integer

    # File metadata for smart caching
    attribute :file_size, :integer
    attribute :file_mtime, :integer

    # Format tracking (v5 schema support)
    attribute :format, :string
    attribute :variable_font, :boolean, default: false
    attribute :variable_axes, :string, collection: true

    # Face traits for scoped resolution and fallback policy
    # (fontist/fontist#706, index format v5). Optional: an index written
    # before v5 has none of them and is rebuilt once.
    attribute :wws_family_name, :string
    attribute :wws_subfamily_name, :string
    attribute :family_aliases, :string, collection: true
    attribute :style_aliases, :string, collection: true
    attribute :postscript_name, :string
    attribute :kind, :string
    attribute :font_class, :string
    attribute :group, :string
    attribute :native_name, :string
    attribute :weight, :integer
    attribute :italic, :boolean
    attribute :axis_facts, VariationAxis, collection: true

    alias :type :subfamily

    key_value do
      map "path", to: :path
      map "full_name", to: :full_name
      map "family_name", to: :family_name
      map "type", to: :subfamily
      map "collection_index", to: :collection_index
      map "preferred_family_name", to: :preferred_family_name
      map "preferred_subfamily_name", to: :preferred_subfamily_name
      map "file_size", to: :file_size
      map "file_mtime", to: :file_mtime
      map "format", to: :format
      map "variable_font", to: :variable_font
      map "variable_axes", to: :variable_axes
      map "wws_family_name", to: :wws_family_name, render_nil: false
      map "wws_subfamily_name", to: :wws_subfamily_name, render_nil: false
      map "family_aliases", to: :family_aliases, render_empty: false
      map "style_aliases", to: :style_aliases, render_empty: false
      map "postscript_name", to: :postscript_name, render_nil: false
      map "kind", to: :kind, render_nil: false
      map "font_class", to: :font_class, render_nil: false
      map "group", to: :group, render_nil: false
      map "native_name", to: :native_name, render_nil: false
      map "weight", to: :weight, render_nil: false
      map "italic", to: :italic, render_nil: false
      map "axis_facts", to: :axis_facts, render_empty: false
    end
  end

  # Scan metadata for a system index collection, persisted in a
  # companion file beside the index (an index file is a flat entry
  # list and cannot carry scalars). Restoring it across processes is
  # what makes the 30-minute scan threshold and the directory-mtime
  # change check work at all.
  class SystemIndexMetadata < Lutaml::Model::Serializable
    attribute :last_scan_time, :integer, default: -> { 0 }
    attribute :directory_mtimes, :string, collection: true, default: -> { [] }
    attribute :format_version, :integer, default: -> { 0 }

    key_value do
      map "last_scan_time", to: :last_scan_time
      map "directory_mtimes", to: :directory_mtimes
      map "format_version", to: :format_version
    end

    def self.load(path)
      return new unless File.exist?(path)

      from_yaml(File.read(path))
    rescue Lutaml::Model::Error, Psych::SyntaxError, TypeError
      new
    end

    def save(path)
      File.write(path, to_yaml)
    end
  end

  class SystemIndexFontCollection < Lutaml::Model::Collection
    include Utils::Locking

    instances :fonts, SystemIndexFont
    attr_accessor :path, :paths_loader

    # Metadata for smart change detection. The format generation lives
    # only in the companion metadata file (see restore_metadata); it is
    # never serialized into the entry list itself.
    attribute :last_scan_time, :integer, default: -> { 0 }
    attribute :directory_mtimes, :string, collection: true, default: -> { [] }
    attribute :format_version, :integer, default: -> { 0 }

    key_value do
      # A bare entry list: the scan metadata lives in a companion
      # metadata file (see SystemIndexMetadata), because a flat list
      # cannot carry scalars and lutaml ignores scalar maps declared
      # alongside map_instances
      map_instances to: :fonts
    end

    # Older fontist versions serialized the entries under a `fonts:` key
    # together with inline scan metadata. Accept that shape so an index
    # written by a released gem parses as its entry list instead of a
    # single blank entry (which check_index reports as corruption).
    def self.from_yaml(content, options = {})
      legacy = legacy_font_entries(content)
      super(legacy ? Array(legacy).to_yaml : content, options)
    end

    def self.legacy_font_entries(content)
      data = YAML.safe_load(content, aliases: true)
      data.is_a?(Hash) ? data["fonts"] : nil
    rescue StandardError
      nil
    end

    # Don't rebuild index more frequently than this (in seconds)
    INDEX_REBUILD_THRESHOLD = 30 * 60 # 30 minutes

    # Index entry shape generation. v2 stored one entry per named instance
    # of variable fonts but left the `variable_font`/`format` metadata
    # unset; v3 persists both, so static-default resolution can tell
    # variable files from static ones; v4 persists `collection_index`, so a
    # collection face's OS/2 weight can be read without falling back to the
    # collection's first face (metanorma/metanorma-pdfa#134). v5 persists the
    # face traits scoped resolution and fallback policy consume
    # (WWS names, aliases, PostScript name, kind, group, native name, style
    # weight/italic and axis facts; fontist/fontist#706). Bump when the
    # entry shape changes again: persisted indexes carrying an older
    # generation cannot answer the current lookups and force a rebuild.
    INDEX_FORMAT_VERSION = 5

    def metadata_path
      "#{@path}.metadata.yml"
    end

    def persist_metadata
      return unless @path

      SystemIndexMetadata
        .new(last_scan_time: last_scan_time,
             directory_mtimes: directory_mtimes,
             format_version: INDEX_FORMAT_VERSION)
        .save(metadata_path)
    end

    def restore_metadata
      return unless @path

      meta = SystemIndexMetadata.load(metadata_path)
      self.last_scan_time = meta.last_scan_time
      self.directory_mtimes = meta.directory_mtimes
      self.format_version = meta.format_version
    end

    # Whether the persisted index predates the current entry shape. A
    # v1 index answers every lookup of a variable font's non-default
    # families with "missing" (the file registered only under its
    # default instance), and the directory-mtime fast paths would keep
    # trusting it forever, so the generation mismatch itself is the
    # staleness signal. A collection with no companion metadata file is
    # fresh or in-process memory, not a persisted v1 volume: treating
    # it as stale would discard every cached entry on the next rebuild.
    def stale_format?
      return false unless @path && File.exist?(metadata_path.to_s)

      format_version.to_i != INDEX_FORMAT_VERSION
    end

    def set_path(path)
      @path = path
    end

    def set_path_loader(paths_loader)
      @paths_loader = paths_loader
    end

    def self.from_file(path:, paths_loader:)
      # If the file does not exist, return a new collection
      return new.set_content(path, paths_loader) unless File.exist?(path)

      from_yaml(File.read(path)).set_content(path, paths_loader)
    rescue Lutaml::Model::Error, Psych::SyntaxError, TypeError
      # Corrupt or unreadable index files degrade to an empty
      # collection; the next rebuild rewrites them
      new.set_content(path, paths_loader)
    end

    def set_content(path, paths_loader)
      tap do |content|
        content.set_path(path)
        content.set_path_loader(paths_loader)
        content.restore_metadata
      end
    end

    ALLOWED_KEYS = %i[path full_name family_name type].freeze

    # Optional metadata keys for optimization (not required for validity)
    OPTIONAL_KEYS = %i[file_size file_mtime].freeze

    # Check if the content has all required keys
    def check_index
      Fontist.formulas_repo_path_exists!

      Array(fonts).each do |font|
        missing_keys = ALLOWED_KEYS.reject do |key|
          font.send(key)
        end

        raise_font_index_corrupted(font, missing_keys) if missing_keys.any?
      end
    end

    def to_file(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, to_yaml)
    end

    def find(font, style, format_spec: nil)
      rebuild_if_stale_format!
      current_fonts = index

      return nil if current_fonts.nil? || current_fonts.empty?

      bucket = family_lookup(current_fonts)[font.to_s.downcase] || []
      found_fonts =
        if style.nil?
          bucket
        else
          bucket.select { |file| file.type&.casecmp?(style) }
        end

      # Apply format filtering if specified
      if format_spec&.has_constraints? && found_fonts
        require_relative "format_matcher"
        matcher = FormatMatcher.new(format_spec)
        found_fonts = matcher.filter_indexed_fonts(found_fonts)
      end

      found_fonts.empty? ? nil : found_fonts
    end

    # Rebuild once per process when the persisted index predates
    # INDEX_FORMAT_VERSION. Runs even under read_only_mode: a stale
    # generation answers every lookup of a variable font's non-default
    # families with "missing", which is worse than a one-off rebuild.
    # Only a VALID, non-empty persisted index heals: a fresh environment
    # (no file yet) and a corrupt file (the corruption path explains the
    # removal fix) take their normal routes.
    def rebuild_if_stale_format!
      return if @format_check_done

      @format_check_done = true
      return unless @path && File.exist?(@path.to_s)
      return if fonts.nil? || fonts.empty?

      # A corrupt index keeps its documented contract: the corruption
      # error with the removal hint, not a silent heal.
      check_index

      restore_metadata
      return unless stale_format?

      Fontist.ui.warn(
        "Font index format changed (v#{format_version.to_i} -> " \
        "v#{INDEX_FORMAT_VERSION}); rebuilding once.",
      )
      build(forced: true)
      mark_verified!
    end

    # Drops the cached family lookup; called when fonts are removed in
    # place (a rebuild replaces the fonts array, which re-keys the
    # lookup by itself)
    def invalidate_lookups!
      @family_lookup_fonts_id = nil
    end

    # O(1) family-name lookup over the indexed fonts; rebuilt whenever
    # the fonts array identity changes
    def family_lookup(current_fonts)
      fonts_id = Array(current_fonts).object_id
      if @family_lookup_fonts_id != fonts_id
        @family_lookup_fonts_id = fonts_id
        @family_lookup = Array(current_fonts)
          .group_by { |file| file.family_name&.downcase }
      end
      @family_lookup
    end

    def index
      if @read_only_mode && !fonts.nil?
        return fonts
      end

      return fonts unless index_changed?

      # Notify user about index rebuild for large collections
      paths = @paths_loader&.call || []
      if (paths.size > 100) && !@verbose
        Fontist.ui.say("Building font index (#{paths.size} fonts found, this may take a while...)")
      end

      build
      check_index

      # A completed rebuild is the scan verification for this session,
      # and it must also land the scan metadata: index files written by
      # older fontist versions predate last_scan_time and
      # directory_mtimes, and without them recently_scanned? and
      # directories_unchanged? stay false forever, so every lookup
      # rescans and re-parses the whole index
      save_metadata
      mark_verified!

      fonts
    end

    # Enable read-only mode for operations that don't need index rebuilding
    # This is used during manifest compilation to avoid expensive index checks
    def read_only_mode
      @read_only_mode = true
      self
    end

    # Disable read-only mode so future `index` calls go through
    # `index_changed?` again. Paired with `read_only_mode` to scope the
    # optimization to a single block (see Manifest.with_performance_optimizations).
    def disable_read_only_mode
      @read_only_mode = false
      self
    end

    def index_changed?
      # Verified first: a location that holds no fonts leaves the index
      # empty after its rebuild, and treating empty as unbuilt would rescan
      # the disk on every lookup. Installs reach the index via add_font.
      return false if @index_check_done # already verified in this session
      return true if fonts.nil? || fonts.empty?

      # Quick check: if index was scanned recently, trust it
      if recently_scanned?
        Fontist.ui.debug("System index scanned #{time_since_scan} seconds ago, skipping check")
        @index_check_done = true
        return false
      end

      # Quick check: if directories haven't changed, trust the index
      if directories_unchanged?
        Fontist.ui.debug("Font directories unchanged, skipping full scan")
        @index_check_done = true
        # Update last scan time to extend validity
        self.last_scan_time = Time.now.to_i
        save_metadata
        return false
      end

      # At this point we need to do a full scan
      Fontist.ui.debug("Font directories changed or stale, performing full scan")

      # Cache the paths loader results to avoid repeated Dir.glob calls
      @cached_current_paths ||= @paths_loader&.call&.sort&.uniq || []

      excluded_paths_in_current = @cached_current_paths.select do |path|
        excluded?(path)
      end

      changed = @cached_current_paths != (font_paths + excluded_paths_in_current).uniq.sort

      # Mark as verified if unchanged, so we don't check again in this session
      @index_check_done = true unless changed

      changed
    end

    # Mark this index as verified, skipping future index_changed? checks
    # Used after successfully loading the index from file
    def mark_verified!
      @index_check_done = true
      self
    end

    # Reset verification flag (for testing or forcing re-check)
    def reset_verification!
      @index_check_done = false
      @cached_current_paths = nil
      self
    end

    def update(verbose: false, stats: nil)
      tap do |col|
        col.fonts = detect_paths(@paths_loader&.call || [], verbose: verbose,
                                                            stats: stats)
      end
    end

    def build(forced: false, verbose: false, stats: nil)
      if forced
        return rebuild_with_lock(verbose: verbose, stats: stats,
                                 honor_recent: false)
      end

      previous_index = load_index
      updated_fonts = update

      if changed?(updated_fonts, previous_index.fonts || [])
        # Store the updated fonts so we don't need to call update again
        @pending_fonts = updated_fonts.fonts
        rebuild_with_lock(verbose: verbose, stats: stats)
      end

      self
    end

    def rebuild(verbose: false, stats: nil)
      build(forced: true, verbose: verbose, stats: stats)
    end

    private

    def rebuild_with_lock(verbose: false, stats: nil, honor_recent: true)
      # Use file locking to prevent concurrent rebuilds across processes
      lock_path = index_lock_path
      start_time = Time.now

      lock(lock_path) do
        # Re-check if another process already rebuilt while we waited
        # for lock. Forced rebuilds (add_font, explicit rebuild) carry
        # write intent and must always rescan: honoring the recent
        # rebuild here served the pre-write index and silently dropped
        # the font that triggered the rebuild
        if honor_recent && File.exist?(@path)
          existing = self.class.from_file(path: @path,
                                          paths_loader: @paths_loader)

          # If recently rebuilt by another process, use that instead
          if existing.last_scan_time &&
              (Time.now.to_i - existing.last_scan_time.to_i) < 60
            Fontist.ui.debug("Index recently rebuilt by another process, using existing")
            self.fonts = existing.fonts
            self.last_scan_time = existing.last_scan_time
            self.directory_mtimes = existing.directory_mtimes
            @pending_fonts = nil
            return self
          end
        end

        # Use pending fonts if available (from build), otherwise update with verbose
        if @pending_fonts
          self.fonts = @pending_fonts
          @pending_fonts = nil
        else
          updated_fonts = update(verbose: verbose, stats: stats)
          self.fonts = updated_fonts.fonts
        end

        self.last_scan_time = Time.now.to_i
        self.directory_mtimes = scan_directory_mtimes.map { |k, v| "#{k}:#{v}" }
        to_file(@path)
        persist_metadata

        # Show completion message for large collections
        elapsed = Time.now - start_time
        font_count = fonts&.size || 0
        if font_count > 100
          Fontist.ui.say("Font index built: #{font_count} fonts indexed in #{elapsed.round(1)}s")
        end
      end

      self
    end

    def index_lock_path
      "#{@path}.lock"
    end

    def load_index
      index = self.class.from_file(path: @path, paths_loader: @paths_loader)
      index.check_index
      index
    end

    def font_paths
      fonts.map(&:path).uniq.sort
    end

    def changed?(this_fonts, that_fonts)
      this_fonts.map(&:path).uniq.sort != that_fonts.map(&:path).uniq.sort
    end

    def recently_scanned?
      return false unless last_scan_time

      time_since_scan < INDEX_REBUILD_THRESHOLD
    end

    def time_since_scan
      Time.now.to_i - last_scan_time.to_i
    end

    def directories_unchanged?
      current_mtimes = scan_directory_mtimes
      stored_mtimes = parse_directory_mtimes

      return false if stored_mtimes.empty?

      current_mtimes == stored_mtimes
    end

    def scan_directory_mtimes
      dirs = extract_font_directories
      dirs.to_h { |dir| [dir, directory_mtime(dir)] }
    end

    def directory_mtime(dir)
      return 0 unless File.directory?(dir)

      File.mtime(dir).to_i
    rescue Errno::ENOENT, Errno::EACCES
      0
    end

    def extract_font_directories
      # Extract base directories from the paths that will be globbed
      # This uses the actual system configuration it will scan
      os = Fontist::Utils::System.user_os.to_s
      templates = SystemFont.system_config["system"][os]["paths"]

      # Extract directory part before wildcards
      base_dirs = templates.filter_map do |pattern|
        # Remove glob patterns to get base directory
        pattern.split("/*").first
      end.uniq

      # Add fontist fonts directory
      base_dirs << Fontist.fonts_path.to_s

      base_dirs
    end

    def parse_directory_mtimes
      return {} unless directory_mtimes

      directory_mtimes.to_h do |entry|
        dir, mtime = entry.split(":", 2)
        [dir, mtime.to_i]
      end
    end

    def save_metadata
      return unless @path

      # Update metadata
      self.last_scan_time = Time.now.to_i
      self.directory_mtimes = scan_directory_mtimes.map { |k, v| "#{k}:#{v}" }

      # Save to file
      to_file(@path)
      persist_metadata
    end

    def detect_paths(paths, verbose: false, stats: nil)
      # A generation change invalidates every cached parse in one sweep:
      # v1 entries (one per file) cannot be reused to build v2 lookups
      # (one per named instance), and the per-file cache fast path would
      # otherwise keep serving the stale entry for every unchanged file.
      existing_fonts_by_path =
        stale_format? ? {} : (fonts&.group_by(&:path) || {})

      # Initialize stats if not provided
      stats ||= IndexStats.new if verbose
      stats.total_fonts = paths.size if stats

      sorted_paths = paths.sort.uniq

      # The scan runs sequentially. Fontisan parsing is GVL-bound Ruby,
      # so measured on 600 cache-miss fonts a single thread (2.3s) is
      # faster than eight threads (3.3s), and fontisan memoizes parses
      # per process, which bounds rescan costs anyway. Concurrency here
      # previously meant forks, whose inherited heaps transiently
      # multiplied host RSS up to 9x inside memory-capped metanorma
      # compiles (fontist#510), and Marshal crashes on cached entries
      # (fontist#508); Windows additionally suffered fontisan tempfile
      # races under concurrent scans. Sequential serves every case
      # Sequential serves every case
      process_paths_sequential(sorted_paths, existing_fonts_by_path,
                               verbose: verbose, stats: stats)
    end

    def process_paths_sequential(sorted_paths, existing_fonts_by_path,
verbose:, stats:)
      spinner_chars = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"]
      spinner_index = 0

      # Show minimal progress for large collections even in non-verbose mode
      show_minimal_progress = !verbose && sorted_paths.size > 100
      progress_interval = sorted_paths.size > 1000 ? 100 : 50

      misses = []
      slots = sorted_paths.each_with_index.map do |path, index|
        if verbose && stats
          display_progress(index + 1, sorted_paths.size, path, spinner_chars,
                           spinner_index)
        elsif show_minimal_progress && (((index + 1) % progress_interval).zero? || index == sorted_paths.size - 1)
          # Show minimal progress every N fonts or at the end
          Fontist.ui.say("Scanning fonts: #{index + 1}/#{sorted_paths.size}...")
        end
        spinner_index += 1

        cached = existing_fonts_by_path[path]
        if reusable_cache?(path, cached, stats: stats)
          cached
        else
          misses << path unless excluded?(path)
          path
        end
      end

      rows = scan_rows_by_path(misses)
      results = slots.flat_map do |slot|
        slot.is_a?(String) ? entries_for_miss(slot, rows[slot], stats) : slot
      end.compact

      clear_progress_line if verbose
      results
    end

    def reusable_cache?(path, cached, stats:)
      # Fast path: reuse cached metadata if file unchanged
      if cached&.any? && file_unchanged?(path, cached.first)
        stats&.record_cache_hit
        true
      else
        stats&.record_cache_miss
        false
      end
    end

    # One batch scan for every cache miss. The digest and name decoding run
    # inside Fontisan.scan; no forks, no threads here.
    def scan_rows_by_path(paths)
      return {} if paths.empty?

      Fontisan.scan(paths).group_by(&:path)
    end

    def entries_for_miss(path, rows, stats)
      return if excluded?(path)

      if ScanRowFonts.usable?(rows)
        build_entries_from_rows(path, rows)
      else
        # A failing or unusual file keeps the per-file path, so its error
        # text and stats are exactly what they were before batching.
        detect_fonts(path, stats: stats)
      end
    end

    def build_entries_from_rows(path, rows)
      if rows.first.collection?
        ScanRowFonts.warn_collection_extension(path)
        rows.map do |row|
          parse_font(ScanRowFonts.collection_face(row), path,
                     format: ScanRowFonts.format_for(path),
                     variable_font: false,
                     collection_index: row.collection_index)
        end
      else
        ScanRowFonts.warn_file_extension(path, rows.first)
        font_file = ScanRowFonts.file_font(rows.first, path)
        entries = variable_font_entries(font_file, path)
        if entries.empty?
          parse_font(font_file, path,
                     format: font_file.format,
                     variable_font: font_file.variable)
        else
          entries
        end
      end
    end

    def display_progress(current, total, path, spinner_chars,
spinner_index = nil)
      spinner_index ||= (current / 10) % spinner_chars.length
      spinner = spinner_chars[spinner_index % spinner_chars.length]

      display_path = path
      max_path_len = 60
      if display_path.length > max_path_len
        display_path = "...#{display_path[-max_path_len..]}"
      end

      progress = "#{current}/#{total}"
      print "\r#{Paint[spinner,
                       :cyan]} #{Paint[progress,
                                       :yellow]} #{Paint[display_path, :white]}"
      print " " * [0, 80 - display_path.length - progress.length - 3].max
      $stdout.flush
    end

    def clear_progress_line
      print "\r#{' ' * 80}\r"
    end

    def file_unchanged?(path, cached_font)
      return false unless File.exist?(path)
      return false unless cached_font.file_size && cached_font.file_mtime

      current_size = File.size(path)
      current_mtime = File.mtime(path).to_i

      cached_font.file_size == current_size &&
        cached_font.file_mtime == current_mtime
    rescue Errno::ENOENT, Errno::EACCES
      false
    end

    def detect_fonts(path, stats: nil)
      return if excluded?(path)

      gather_fonts(path)
    rescue Errors::FontIndexabilityValidationError => e
      stats&.record_validation_failure
      print_validation_error(e, path)
    rescue Errors::FontFileError => e
      stats&.record_error
      print_recognition_error(e, path)
    end

    def excluded?(path)
      excluded_fonts.include?(File.basename(path))
    end

    def excluded_fonts
      @excluded_fonts ||= YAML.load_file(Fontist.excluded_fonts_path)
    end

    # Dispatch a file to the file-font or collection parser based on its actual
    # magic bytes, not its extension. Some vendors ship files with misleading
    # extensions (notably macOS ships a single OpenType-CFF font as
    # `SauberScript.ttc` inside its private FontServices framework). Trusting
    # the extension causes such files to be routed through the collection
    # parser, which correctly rejects them, producing spurious "not recognized"
    # warnings.
    def gather_fonts(path)
      case Fontisan::FontLoader.detect_format(path)
      when :ttc, :otc
        detect_collection_fonts(path)
      when :ttf, :otf, :woff, :woff2
        detect_file_font(path)
      else
        print_recognition_error(Errors::UnknownFontTypeError.new(path), path)
      end
    rescue Errno::ENOENT, Errno::EACCES, IOError => e
      print_recognition_error(Errors::FontFileError.new(e.message), path)
    end

    def print_validation_error(exception, path)
      Fontist.ui.debug(<<~MSG.chomp)
        Skipping corrupt/invalid font: #{File.basename(path)}
        Validation failed: #{exception.message}
      MSG
      nil
    end

    def print_recognition_error(exception, path)
      Fontist.ui.error(<<~MSG.chomp)
        #{exception.inspect}
        Warning: File at #{path} not recognized as a font file.
      MSG
      nil
    end

    def detect_file_font(path)
      font_file = FontFile.from_path(path)

      entries = variable_font_entries(font_file, path)
      return entries unless entries.empty?

      parse_font(font_file, path,
                 format: font_file.format,
                 variable_font: font_file.variable)
    end

    # One index entry per named instance of a variable font: a variable
    # file answers every lookup only if each family/style pair it carries
    # is indexed separately — the name table alone registers just the
    # default instance ("Fira Code Light"), leaving find_styles blind to
    # the rest of the set.
    def variable_font_entries(font_file, path)
      instances = font_file.variable_instances
      return [] if instances.empty?

      file_size = begin
        File.size(path)
      rescue StandardError
        0
      end
      file_mtime = begin
        File.mtime(path).to_i
      rescue StandardError
        0
      end

      base = font_file.preferred_family_name || font_file.family
      instances.map do |instance|
        family = instance[:family]
        SystemIndexFont.new(
          path: path,
          full_name: instance[:full_name],
          family_name: family,
          subfamily: instance[:style],
          preferred_family_name: base,
          preferred_subfamily_name: instance[:style],
          file_size: file_size,
          file_mtime: file_mtime,
          format: font_file.format,
          variable_font: font_file.variable,
          weight: face_name_weight(instance[:style]),
          italic: face_name_italic(instance[:style]),
          kind: face_kind(font_file.format, font_file.variable),
        )
      end
    end

    def detect_collection_fonts(path)
      format = Fontisan::FontLoader.detect_format(path)&.to_s
      CollectionFile.from_path(path) do |collection|
        collection.map.with_index do |font_file, index|
          parse_font(font_file, path, format: format, variable_font: false,
                                      collection_index: index)
        end
      end
    end

    def parse_font(font_file, path, format:, variable_font:,
                   collection_index: nil)
      # Skip fonts with incomplete metadata
      unless font_file.full_name && font_file.family
        warn_incomplete_metadata(path)
        return nil
      end

      # Get file metadata for caching
      file_size = begin
        File.size(path)
      rescue StandardError
        0
      end
      file_mtime = begin
        File.mtime(path).to_i
      rescue StandardError
        0
      end

      SystemIndexFont.new(
        path: path,
        full_name: font_file.full_name,
        family_name: font_file.family,
        subfamily: font_file.subfamily,
        collection_index: collection_index,
        preferred_family_name: font_file.preferred_family_name,
        preferred_subfamily_name: font_file.preferred_subfamily_name,
        file_size: file_size,
        file_mtime: file_mtime,
        format: format,
        variable_font: variable_font,
        postscript_name: font_file.postscript_name,
        weight: face_name_weight(font_file.preferred_subfamily_name ||
                                 font_file.subfamily),
        italic: face_name_italic(font_file.preferred_subfamily_name ||
                                 font_file.subfamily),
        kind: face_kind(format, variable_font),
      )
    end

    # The style weight implied by a style name (the scoped policy's fallback
    # when a font carries no OS/2 weight fact). nil when the name carries no
    # canonical keyword.
    def face_name_weight(style)
      Fontist::Weights.canonical_for(style.to_s)
    end

    def face_name_italic(style)
      style.to_s.match?(/italic|oblique/i)
    end

    # The font format as the font menus show it: variable when the file has
    # fvar, else the outline kind the format names (TrueType for .ttf/.ttc,
    # OpenType for .otf/.otc).
    def face_kind(format, variable)
      return "variable" if variable

      case format.to_s
      when "ttf", "ttc" then "truetype"
      when "otf", "otc" then "opentype"
      end
    end

    def filter_valid_fonts(fonts)
      fonts.select do |font|
        missing_keys = ALLOWED_KEYS.reject { |key| font.send(key) }

        next true if missing_keys.empty?

        warn_font_metadata_incomplete(font, missing_keys)
      end
    end

    def warn_font_metadata_incomplete(font, missing_keys)
      Fontist.ui.error(<<~MSG.chomp)
        Skipping font with incomplete metadata: #{font.path}
        Missing attributes: #{missing_keys.join(', ')}.
        This font will not be indexed, but Fontist will continue to work.
      MSG
    end

    def warn_incomplete_metadata(path)
      Fontist.ui.error(<<~MSG.chomp)
        Skipping font with incomplete metadata: #{path}
        Missing attributes: full_name, family_name.
        This font will not be indexed, but Fontist will continue to work.
      MSG
    end

    def raise_font_index_corrupted(font, missing_keys)
      raise(Errors::FontIndexCorrupted, <<~MSG.chomp)
        Font index is corrupted.
        Item #{font.inspect} misses required attributes: #{missing_keys.join(', ')}.
        You can remove the index file (#{@path}) and try again.
      MSG
    end
  end

  class SystemIndex
    include Utils::Locking

    # The memoized system index. In a worker Ractor this is the read-only
    # SnapshotCollection of the published state; the main Ractor's collection
    # is keyed by the configured index path and rebuilt when it changes
    # (fontist/fontist#643).
    def self.system_index
      return snapshot_collection(:system) if Fontist.context.read_only?

      cached_collection(:system_index_system,
                        Fontist.system_index_path) do |path|
        SystemIndexFontCollection.from_file(
          path: path,
          paths_loader: -> { SystemFont.font_paths },
        )
      end
    end

    def self.fontist_index
      return snapshot_collection(:fontist) if Fontist.context.read_only?

      cached_collection(:system_index_fontist,
                        Fontist.fontist_index_path) do |path|
        SystemIndexFontCollection.from_file(
          path: path,
          paths_loader: -> { SystemFont.fontist_font_paths },
        )
      end
    end

    # Reset cached indexes (useful for testing)
    def self.reset_cache
      Fontist.context.local_delete(:system_index_system)
      Fontist.context.local_delete(:system_index_fontist)
    end

    # Rebuild the memoized collections this process has already loaded
    # (fontist/fontist#711). The legacy collections share their index files
    # with the OOP indexes; refreshing a loaded collection keeps it in step
    # with a {Fontist::SystemFont.reload} delta. Collections not loaded yet
    # are left to build lazily.
    def self.refresh_cached!(keys: %i[system fontist])
      mapping = { system: :system_index_system,
                  fontist: :system_index_fontist }
      Array(keys).each do |name|
        memo = Fontist.context.local_get(mapping[name])
        next unless memo

        collection = memo[:collection]
        next unless collection.respond_to?(:build)

        collection.reset_verification!
        collection.build(forced: true)
      end
    end

    def self.snapshot_collection(name)
      Indexes::SnapshotCollection.new(Fontist.context.index_entries(name))
    end
    private_class_method :snapshot_collection

    # The memoized collection for +path+: rebuilt when the configured index
    # path changes (a test or a FONTIST_PATH switch), and validated once.
    def self.cached_collection(key, path)
      memo = Fontist.context.local_get(key)
      return memo[:collection] if memo && memo[:path] == path.to_s

      collection = yield path
      if File.exist?(path)
        collection.check_index
        collection.mark_verified!
      end
      Fontist.context.local_set(key,
                                { path: path.to_s, collection: collection })
      collection
    end
    private_class_method :cached_collection

    # Rebuild the system font index
    # Called after installing fonts to system directories (e.g., apple_cdn)
    def self.rebuild(verbose: false)
      system_index.rebuild(verbose: verbose)
      Fontist.ui.success("System font index rebuilt successfully.") if verbose
    end

    # def build_index
    #   lock(lock_path) do
    #     do_build_index
    #   end
    # end

    # def lock_path
    #   Utils::Cache.lock_path(@index_path)
    # end
  end
end
