# frozen_string_literal: true

module Fontist
  # Pure-Ruby mirror of the Rust kernel's discovery tables (`env.rs`,
  # `fontconfig.rs`, `generic.rs`, `metric.rs` in fontist-rs): platform font
  # folders, config-readable fontconfig folders, generic family lists and
  # metric-compatible candidates.
  #
  # Every method is a pure function of its `env` argument (a Hash with
  # `:os`, `:root`, `:home`, `:xdg_data_home`, `:xdg_data_dirs`,
  # `:xdg_config_home`, `:fontconfig_file`, `:fontconfig_path`, `:flatpak`,
  # `:windir`, `:local_app_data`) — no process environment is read, so callers
  # describe any system and tests describe a temporary one.
  #
  # Adapted from `craft-font-catalog`'s `env.rs`, `fontconfig.rs`,
  # `generic.rs` and `metric.rs` (storytold/craft-libs rev
  # 80903f65e3bde87b7fceca75753fa21a24e124ee; MIT OR Apache-2.0, Copyright
  # (c) 2026 ArtCraft Team and the Craft contributors) and DesignCraft's
  # `scoped.rs` substitute table (storytold/designcraft main f141dd47; MIT OR
  # Apache-2.0).
  module Discovery
    MAX_INCLUDE_DEPTH = 8
    MAX_FILES = 512
    MAX_FILE_BYTES = 1 << 20
    MAX_DIR_ENTRIES = 16_384

    FALLBACK_FAMILY = "Source Sans 3"

    # The font-file extensions a directory scan accepts, in any case: the
    # same set as fontist-rs `catalog::FONT_FILE_EXTENSIONS` (explicit files
    # and platform-listed files are taken whatever their extension).
    CATALOG_FONT_EXTENSIONS = RactorSupport.deep_freeze(%w[ttf otf ttc otc])

    OSES = %w[macos windows unix haiku none].freeze
    GENERIC_OSES = %w[windows macos unix haiku].freeze

    GENERIC_NAMES = {
      ["sans-serif", "windows"] => %w[Arial Segoe\ UI Tahoma Verdana],
      ["sans-serif", "macos"] => ["Helvetica", "Helvetica Neue", "Arial"],
      ["sans-serif", "unix"] => ["DejaVu Sans", "Noto Sans", "Liberation Sans",
                                 "Cantarell", "Ubuntu", "FreeSans"],
      ["sans-serif", "haiku"] => ["Noto Sans", "DejaVu Sans"],
      ["serif", "windows"] => ["Times New Roman", "Cambria", "Georgia"],
      ["serif", "macos"] => ["Times", "Times New Roman", "New York"],
      ["serif", "unix"] => ["DejaVu Serif", "Noto Serif", "Liberation Serif",
                            "FreeSerif"],
      ["serif", "haiku"] => ["Noto Serif", "DejaVu Serif"],
      ["monospace", "windows"] => ["Consolas", "Cascadia Mono", "Courier New"],
      ["monospace", "macos"] => ["Menlo", "SF Mono", "Monaco", "Courier",
                                 "Courier New"],
      ["monospace", "unix"] => ["DejaVu Sans Mono", "Noto Sans Mono",
                                "Liberation Mono", "FreeMono"],
      ["monospace", "haiku"] => ["Noto Sans Mono", "DejaVu Sans Mono"],
      ["system-ui", "windows"] => ["Segoe UI", "Tahoma"],
      ["system-ui", "macos"] => [".SF NS", "SF Pro", "SF Pro Text",
                                 "Helvetica Neue", "Lucida Grande"],
      ["system-ui", "unix"] => ["Cantarell", "Ubuntu", "Noto Sans",
                                "DejaVu Sans"],
      ["system-ui", "haiku"] => ["Noto Sans"],
    }.freeze

    # The substitute table from DesignCraft's `ScopedFonts::substitute_family`.
    SUBSTITUTES = RactorSupport.deep_freeze(
      {
        "calibri" => ["Carlito", "Liberation Sans"],
        "calibri light" => ["Carlito", "Liberation Sans"],
        "cambria" => ["Caladea", "Liberation Serif"],
        "cambria math" => ["Caladea", "Liberation Serif"],
        "arial" => ["Liberation Sans", "Arial", "Helvetica"],
        "helvetica" => ["Liberation Sans", "Arial", "Helvetica"],
        "times new roman" => ["Liberation Serif", "Times New Roman", "Times"],
        "times" => ["Liberation Serif", "Times New Roman", "Times"],
        "courier new" => ["Liberation Mono", "Courier New", "Courier"],
        "courier" => ["Liberation Mono", "Courier New", "Courier"],
      },
    )

    JAPANESE_SERIF_SUBSTITUTES = RactorSupport.deep_freeze(%w[
      Source\ Han\ Serif\ JP Noto\ Serif\ JP Noto\ Serif\ CJK\ JP
      Hiragino\ Mincho\ ProN YuMincho Yu\ Mincho BIZ\ UDMincho MS\ Mincho
    ])
    JAPANESE_SANS_SUBSTITUTES = RactorSupport.deep_freeze(%w[
      Source\ Han\ Sans\ JP Noto\ Sans\ JP Noto\ Sans\ CJK\ JP Hiragino\ Sans
      Yu\ Gothic BIZ\ UDPGothic MS\ Gothic
    ])

    METRIC_CANDIDATES = RactorSupport.deep_freeze(
      [
        ["calibri", ["Carlito"]],
        ["arial", ["Liberation Sans"]],
        ["times new roman", ["Liberation Serif"]],
        ["courier new", ["Liberation Mono"]],
        ["cambria", ["Caladea"]],
      ],
    )

    class << self
      # The platform this process runs on, as the kernel names it.
      def current_os
        if RbConfig::CONFIG["host_os"].match?(/darwin/)
          "macos"
        elsif RbConfig::CONFIG["host_os"].match?(/mswin|mingw|cygwin/)
          "windows"
        elsif RbConfig::CONFIG["host_os"].match?(/haiku/)
          "haiku"
        else
          "unix"
        end
      end

      # Normalize an env Hash (symbol or string keys) with defaults matching
      # the Rust `FontEnv::from_process`-style defaults applied by the op.
      def env(input)
        raw = (input || {}).to_h.transform_keys(&:to_sym)
        os = raw[:os] ? normalize_os(raw[:os]) : current_os
        {
          os: os,
          root: raw[:root] ? raw[:root].to_s : "/",
          home: raw[:home]&.to_s,
          xdg_data_home: raw[:xdg_data_home]&.to_s,
          xdg_data_dirs: raw[:xdg_data_dirs]&.to_s,
          xdg_config_home: raw[:xdg_config_home]&.to_s,
          fontconfig_file: raw[:fontconfig_file]&.to_s,
          fontconfig_path: raw[:fontconfig_path]&.to_s,
          flatpak: raw[:flatpak] == true,
          windir: raw[:windir]&.to_s,
          local_app_data: raw[:local_app_data]&.to_s,
        }
      end

      def normalize_os(name)
        case name.to_s.strip.downcase
        when "macos", "mac", "darwin" then "macos"
        when "windows", "win" then "windows"
        when "unix", "linux", "freebsd" then "unix"
        when "haiku" then "haiku"
        when "none", "wasm" then "none"
        else raise ArgumentError, "unknown platform: #{name}"
        end
      end

      # `path` (absolute, as on the real system) under the env's root, with
      # `..` resolved lexically and kept under the root.
      def rooted(env, path)
        parts = []
        path.to_s.split(%r{[/\\]+}).each do |part|
          next if part.empty? || part == "."

          if part == ".."
            parts.pop
          else
            parts << part
          end
        end
        root = env[:root].to_s
        root = "/" if root.empty?
        File.join(root, *parts)
      end

      def data_home(env)
        xdg = env[:xdg_data_home]
        return xdg if xdg && absolute?(xdg)

        home = env[:home]
        home ? File.join(home, ".local", "share") : nil
      end

      def config_home(env)
        xdg = env[:xdg_config_home]
        return xdg if xdg && absolute?(xdg)

        home = env[:home]
        home ? File.join(home, ".config") : nil
      end

      def absolute?(path)
        path.to_s.start_with?("/") || path.to_s.match?(/\A[A-Za-z]:[\\\/]/)
      end

      def windows_fonts(env)
        File.join(env[:windir] || "C:/Windows", "Fonts")
      end

      # The directory part of a list of paths, deduplicated keeping the first
      # (also one folder reached through a link); Windows paths compare
      # ignoring case.
      def dedup_dirs(dirs, ignore_case)
        seen = {}
        dirs.each_with_object([]) do |dir, out|
          key = begin
            File.realpath(dir)
          rescue StandardError
            dir
          end
          key = key.downcase if ignore_case
          next if seen[key]

          seen[key] = true
          out << dir
        end
      end

      def components(path)
        path.to_s.split(%r{[/\\]+}).reject(&:empty?)
      end

      def font_dirs(input)
        env = env(input)
        dirs = []
        case env[:os]
        when "macos"
          dirs.concat(%w[/System/Library/Fonts /Library/Fonts /Network/Library/Fonts]
            .map { |d| rooted(env, d) })
          dirs << File.join(env[:home], "Library", "Fonts") if env[:home]
          dirs << rooted(env, "/System/Library/Assets")
          ["/System/Library/AssetsV2",
           "/System/Library/AssetsV2/PreinstalledAssetsV2/InstallWithOs"].each do |parent|
            real = rooted(env, parent)
            next unless File.directory?(real)

            assets = begin
              Dir.children(real).sort
            rescue StandardError
              []
            end
            assets.each do |entry|
              next unless entry.start_with?("com_apple_MobileAsset_Font")

              dirs << File.join(real, entry)
            end
          end
        when "windows"
          dirs << windows_fonts(env)
          dirs << File.join(env[:local_app_data], "Microsoft", "Windows", "Fonts") if env[:local_app_data]
        when "unix"
          dirs.concat(%w[/usr/share/fonts /usr/local/share/fonts /run/host/fonts
                        /run/host/local-fonts /run/host/user-fonts]
            .map { |d| rooted(env, d) })
          if env[:home]
            dirs << File.join(env[:home], ".local", "share", "fonts")
            dirs << File.join(env[:home], ".fonts")
          end
          data = data_home(env)
          dirs << File.join(data, "fonts") if data
          data_dirs = env[:xdg_data_dirs] || "/usr/local/share:/usr/share"
          data_dirs.split(File::PATH_SEPARATOR).each do |dir|
            next if dir.empty? || !absolute?(dir)

            dirs << File.join(rooted(env, dir), "fonts")
          end
          dirs.concat(fontconfig_dirs(env))
        when "haiku"
          dirs.concat(%w[/boot/system/data/fonts
                        /boot/system/non-packaged/data/fonts]
            .map { |d| rooted(env, d) })
          if env[:home]
            dirs << File.join(env[:home], "config", "data", "fonts")
            dirs << File.join(env[:home], "config", "non-packaged", "data",
                              "fonts")
          end
        end
        dedup_dirs(dirs, env[:os] == "windows")
      end

      def office_font_dirs(input)
        env = env(input)
        case env[:os]
        when "macos"
          dirs = []
          if env[:home]
            dirs << File.join(env[:home], "Library", "Group Containers",
                              "UBF8T346G9.Office", "FontCache", "4",
                              "CloudFonts")
          end
          ["Microsoft Word", "Microsoft Excel", "Microsoft PowerPoint",
           "Microsoft Outlook"].each do |app|
            dirs << rooted(env, "/Applications/#{app}.app/Contents/Resources/DFonts")
          end
          dirs
        when "windows"
          env[:local_app_data] ? [File.join(env[:local_app_data], "Microsoft",
                                            "FontCache", "4", "CloudFonts")] : []
        else
          []
        end
      end

      # The folders the fontconfig configuration for `env` names, in the order
      # it names them.
      def fontconfig_dirs(input)
        env = env(input)
        reader = FontconfigReader.new(env)
        root = fontconfig_root(env)
        reader.file(root, 0) if root
        if (config = config_home(env))
          reader.include(File.join(config, "fontconfig", "fonts.conf"), 0)
          reader.include(File.join(config, "fontconfig", "conf.d"), 0)
        end
        if env[:flatpak]
          reader.file(rooted(env, "/run/host/font-dirs.xml"), 0)
          reader.host = rooted(env, "/run/host")
          reader.file(rooted(env, "/run/host/etc/fonts/fonts.conf"), 0)
        end
        reader.out
      end

      def fontconfig_root(env)
        file = env[:fontconfig_file]
        return file if file && absolute?(file)

        name = file || "fonts.conf"
        dirs = []
        if env[:fontconfig_path]
          parts = env[:fontconfig_path].split(File::PATH_SEPARATOR, -1)
          parts.each_with_index do |part, index|
            if part.empty?
              next if index == parts.length - 1

              dirs << "/"
            else
              dirs << part
            end
          end
        end
        dirs.concat(["/etc/fonts", "/usr/local/etc/fonts"].map { |d| rooted(env, d) })
        dirs.map { |dir| File.join(dir, name) }.find do |path|
          File.file?(path) && File.readable?(path)
        end
      end

      # The families tried for `generic` on `os`, most likely first.
      def generic_names(generic, os)
        GENERIC_NAMES.fetch([generic.to_s, os.to_s], [])
      end

      # The names a generic resolution tries, in order.
      def generic_candidates(generic, os, service, sans_service)
        generic = generic.to_s
        os = normalize_os(os)
        others = lambda do |g|
          GENERIC_OSES.reject { |o| o == os }.flat_map do |o|
            generic_names(g, o)
          end
        end
        out = Array(service).map(&:to_s) + generic_names(generic, os)
        if generic == "system-ui"
          out += Array(sans_service).map(&:to_s) + generic_names("sans-serif", os)
          out += others.call(generic) + others.call("sans-serif")
        else
          out += others.call(generic)
        end
        out
      end

      # The installed family for `generic`: the first candidate the block
      # resolves (the block returns the catalog's canonical family or nil).
      def generic_family(generic, os, service, sans_service)
        key = case generic.to_s
              when "sans-serif", "sans" then "sans-serif"
              when "serif" then "serif"
              when "monospace" then "monospace"
              when "system-ui" then "system-ui"
              else raise ArgumentError, "unknown generic family: #{generic}"
              end
        generic_candidates(key, os, service, sans_service).each do |name|
          found = yield(name)
          return found if found
        end
        nil
      end

      # Metric-compatible candidates for a named family (font-catalog
      # `metric.rs`).
      def metric_family_candidates(family)
        key = family.to_s.strip.downcase
        pair = METRIC_CANDIDATES.find { |name, _| name == key }
        pair ? pair[1].dup : []
      end

      # ---- optional platform font listing (fontist/fontist#711) -----------

      # The platform font service's available fonts: CoreText on macOS,
      # DirectWrite/GDI/registry on Windows. Requires a Rust-backed tier
      # (native or FFI) built with that platform's feature; the Ruby
      # reference tier (and workers) report `available: false` with empty
      # lists. Folder discovery stays the default and cross-platform.
      def platform_listing
        Fontist::Engine.platform_listing
      end

      # Whether this process's tier has a native platform font-listing source.
      def platform_available?
        platform_listing.available?
      end

      # The platform-listed faces as located rows (deterministically sorted).
      def platform_fonts
        platform_listing.fonts
      end

      # The sorted unique paths of the platform-listed faces.
      def platform_files
        platform_listing.files
      end

      # Convenience alias for {Fontist::SystemFont.reload}: incrementally
      # rescan the installed font sources and return the added/changed/removed
      # delta, invalidating the font index caches.
      def reload(platform: nil)
        Fontist::SystemFont.reload(platform: platform)
      end

      # `paths` deduplicated by canonical path at the first occurrence.
      def dedup_paths(paths)
        seen = {}
        Array(paths).each_with_object([]) do |path, out|
          path = path.to_s
          key = catalog_file_key(path)
          next if seen[key]

          seen[key] = true
          out << path
        end
      end

      # `paths` followed by platform-listed files (`platform_files` by
      # default), deduplicated by canonical path at the first occurrence and
      # appended in sorted order. Used to opt the system index into platform
      # listing without duplicating a folder-scanned file; a platform-listed
      # path that is not a regular file is skipped.
      def append_platform_files(paths, platform_files = nil)
        base = Array(paths).map(&:to_s)
        extra = Array(platform_files || self.platform_files).map(&:to_s)
          .uniq.sort_by { |path| catalog_sort_key(path) }
          .select { |path| File.file?(path) }
        return base if extra.empty?

        dedup_paths(base + extra)
      end

      # ---- catalog scanning helpers (Ruby reference; mirrors fontist-rs
      # `catalog.rs` and the kernel `catalog_refresh` op) -------------------

      # The comparison key mirroring Rust `Path` ordering: paths compare by
      # components, not by raw separator bytes, so `a/b.ttf` sorts before
      # `a.ttf` (as in `PathBuf::sort`).
      def catalog_sort_key(path)
        text = path.to_s
        parts = text.split(%r{[/\\]+})
        parts.shift if parts.first.nil? || parts.first.empty?
        root = text.match?(%r{\A[/\\]}) ? ["/"] : []
        root + parts
      end

      # Whether `path` has a font-file extension (`.ttf`, `.otf`, `.ttc`,
      # `.otc` in any case).
      def catalog_font_file?(path)
        extension = File.extname(path.to_s)
        return false if extension.empty?

        CATALOG_FONT_EXTENSIONS.include?(extension[1..].to_s.downcase)
      end

      # The deduplication identity of `path`: its canonical path, case-folded
      # on Windows (mirrors fontist-rs `FontCatalog::file_key`).
      def catalog_file_key(path)
        canonical = begin
          File.realpath(path.to_s)
        rescue SystemCallError, IOError
          path.to_s
        end
        current_os == "windows" ? canonical.downcase : canonical
      end

      # The file's current stamp (`{ len:, modified_ns: }`), or nil when it is
      # not a readable regular file.
      def catalog_file_stamp(path)
        stat = File.stat(path.to_s)
        return nil unless stat.file?

        {
          len: stat.size,
          modified_ns: (stat.mtime.to_r * 1_000_000_000).to_i,
        }
      rescue SystemCallError, IOError
        nil
      end

      # Recursively collect font files under `dir`, skipping a top-level
      # `.staging` folder and looping links (each folder listed once).
      def catalog_collect_dir(dir, top, seen_dirs, out)
        key = catalog_file_key(dir)
        return if seen_dirs[key]

        seen_dirs[key] = true
        entries = begin
          Dir.children(dir)
        rescue SystemCallError, IOError
          return
        end
        entries.sort.each do |name|
          path = File.join(dir, name)
          stat = begin
            File.stat(path)
          rescue SystemCallError, IOError
            next
          end
          if stat.directory?
            next if top && name == ".staging"

            catalog_collect_dir(path, false, seen_dirs, out)
          elsif stat.file? && catalog_font_file?(path)
            out << path
          end
        end
      end

      # The files discoverable from `dirs`, explicit `files` and
      # `platform_files`, in fontist-rs `FontCatalog` source order: each
      # directory sorted in order, then explicit files in order, then
      # platform files sorted; deduplicated by canonical path at the first
      # occurrence. Rows are `{ key:, path:, len:, modified_ns: }`.
      def catalog_discover(dirs: [], files: [], platform_files: [])
        seen_files = {}
        seen_dirs = {}
        found = []
        Array(dirs).each do |dir|
          collected = []
          catalog_collect_dir(dir.to_s, true, seen_dirs, collected)
          collected.sort_by { |path| catalog_sort_key(path) }.each do |path|
            catalog_push_file(path, seen_files, found)
          end
        end
        Array(files).each do |file|
          catalog_push_file(file.to_s, seen_files, found)
        end
        Array(platform_files).map(&:to_s).uniq
          .sort_by { |path| catalog_sort_key(path) }
          .each { |path| catalog_push_file(path, seen_files, found) }
        found
      end

      def catalog_push_file(path, seen_files, found)
        stamp = catalog_file_stamp(path)
        return unless stamp

        key = catalog_file_key(path)
        return if seen_files[key]

        seen_files[key] = true
        found << { key: key, path: path, len: stamp[:len],
                   modified_ns: stamp[:modified_ns] }
      end
      private :catalog_push_file

      # Substitute family candidates for a named family (DesignCraft
      # `ScopedFonts::substitute_family`).
      def substitute_candidates(family)
        family = family.to_s
        lower = family.downcase
        return SUBSTITUTES[lower].dup if SUBSTITUTES.key?(lower)
        return ["Amiri", "Noto Naskh Arabic", "Geeza Pro"] if lower.include?("arabic") || lower.include?("naskh")
        if family.include?("明朝") ||
           (lower.start_with?("koz") && lower.include?("min")) ||
           lower.start_with?("ryumin")
          return JAPANESE_SERIF_SUBSTITUTES.dup
        end
        if family.include?("ゴシック") || lower.start_with?("koz") ||
           lower.start_with?("gothicbbb")
          return JAPANESE_SANS_SUBSTITUTES.dup
        end
        return ["Source Serif 4", "Source Serif Pro", "Liberation Serif"] if lower.start_with?("minion")
        return ["Source Sans 3", "Source Sans Pro", "Liberation Sans"] if lower.start_with?("myriad")
        return ["Kaiti SC", "STKaiti", "KaiTi", "Songti SC"] if family.include?("楷")
        return ["STFangsong", "FangSong", "Songti SC"] if family.include?("仿宋")
        return ["Songti SC", "Noto Serif CJK SC", "SimSun"] if family.include?("宋")
        return ["PingFang SC", "Noto Sans CJK SC", "Microsoft YaHei"] if family.include?("黑") || family.include?("雅黑")
        return ["Songti SC", "Noto Serif CJK SC", "PingFang SC"] if family.each_char.any? { |c| ("\u3400".."\u9fff").cover?(c) }

        []
      end

      # The tag scanner over fontconfig XML: `<dir>`, `<remap-dir>` and
      # `<include>` only, bounded like the Rust reader.
      class FontconfigReader
        attr_accessor :host, :out

        def initialize(env)
          @env = env
          @out = []
          @seen = {}
          @dirs = {}
          @entries_left = MAX_DIR_ENTRIES
          @host = nil
        end

        def include(path, depth)
          if File.directory?(path)
            return if depth > MAX_INCLUDE_DEPTH || @seen.size >= MAX_FILES || @entries_left.zero?

            key = canonical(path)
            return if @dirs[key]

            @dirs[key] = true
            children = begin
              Dir.children(path)
            rescue StandardError
              return
            end
            taken = children.first(@entries_left)
            @entries_left -= taken.size
            files = taken.select do |name|
              name.end_with?(".conf") && name.match?(/\A[0-9]/)
            end.map { |name| File.join(path, name) }.sort
            files.each { |file| self.file(file, depth) }
          else
            file(path, depth)
          end
        end

        def file(path, depth)
          return if depth > MAX_INCLUDE_DEPTH || @seen.size >= MAX_FILES || !File.file?(path)

          key = canonical(path)
          return if @seen[key]

          @seen[key] = true
          return if File.size(path) > MAX_FILE_BYTES

          text = File.binread(path).force_encoding(Encoding::UTF_8)
          return unless text.valid_encoding?

          base = File.dirname(path)
          elements(text).each do |name, attrs, body|
            case name
            when "dir", "remap-dir"
              resolved = resolve(attrs, body, base, false)
              @out << resolved if resolved
            when "include"
              resolved = resolve(attrs, body, base, true)
              include(resolved, depth + 1) if resolved
            end
          end
        end

        private

        def canonical(path)
          File.realpath(path)
        rescue StandardError
          path
        end

        def resolve(attrs, body, base, include_flag)
          value = decode_entities(body).strip
          return nil if value.empty?

          if value.start_with?("~")
            home = @env[:home]
            return nil unless home

            return File.join(home, value[1..].sub(%r{\A/+}, ""))
          end
          if Discovery.absolute?(value)
            if @host
              return File.join(@host, value.sub(%r{\A/+}, ""))
            end

            return Discovery.rooted(@env, value)
          end
          case attr(attrs, "prefix")
          when "xdg"
            home = include_flag ? Discovery.config_home(@env) : Discovery.data_home(@env)
            return nil unless home

            File.join(home, value)
          when "default", "cwd"
            File.join(Dir.pwd, value)
          else
            File.join(base, value)
          end
        end

        def attr(attrs, key)
          rest = attrs.to_s
          while (eq = rest.index("="))
            k = rest[0...eq].strip
            after = rest[(eq + 1)..].to_s.lstrip
            quote = after[0]
            return nil if quote != '"' && quote != "'"

            body = after[1..].to_s
            close = body.index(quote)
            return nil unless close

            return body[0...close] if k == key

            rest = body[(close + 1)..].to_s
          end
          nil
        end

        def decode_entities(text)
          text.gsub("&lt;", "<").gsub("&gt;", ">").gsub("&quot;", '"')
            .gsub("&apos;", "'").gsub("&amp;", "&")
        end

        def elements(src)
          out = []
          i = 0
          while (off = src.index("<", i))
            start = off
            tail = src[start..]
            if tail.start_with?("<!--")
              closing = tail.index("-->")
              break unless closing

              i = start + closing + 3
              next
            end
            close = tail.index(">")
            break unless close

            inner = tail[1...close].to_s
            i = start + close + 1
            name_len = inner.index(/[\s\/]/) || inner.length
            name = inner[0...name_len].to_s
            next unless %w[dir remap-dir include].include?(name)
            next if inner.end_with?("/")

            attrs = inner[name_len..].to_s
            end_tag = "</#{name}>"
            body_len = src.index(end_tag, i)
            break unless body_len

            body = src[i...body_len].to_s
            i = body_len + end_tag.length
            out << [name, attrs, body]
          end
          out
        end
      end
    end

    # A font catalog over configured directories and explicit files with
    # file-stamp based incremental reload (fontist/fontist#711). Mirrors
    # fontist-rs's `FontCatalog` and is served by the product-kernel
    # `catalog_refresh` operation (Ruby reference, native magnus extension
    # and FFI cdylib answer alike).
    #
    # The first {#refresh} reports every discovered file as added; later
    # refreshes report only the files that appeared, changed or disappeared.
    # Sources are rescanned on every refresh, so a directory that was missing
    # when configured is picked up when it appears. Ordering is deterministic:
    # directories in the order added (each directory's font files sorted),
    # then explicit files in the order added, then platform-listed files
    # sorted. A file reachable through more than one source is tracked once,
    # at its first occurrence (canonical-path identity). A top-level
    # `.staging` folder is skipped; directory scans accept `.ttf`, `.otf`,
    # `.ttc` and `.otc` in any case; explicit files and platform-listed files
    # are taken whatever their extension.
    #
    # Platform listing is opt-in ({#with_platform_listing}): the platform's
    # font service (CoreText on macOS, DirectWrite/GDI/registry on Windows)
    # contributes its listed files after the configured sources. Folder
    # discovery stays the default and cross-platform; the Ruby reference tier
    # reports `platform_available?` false and contributes no platform files.
    #
    # Faces are not read unless the catalog was created with
    # `read_faces: true`: the native and FFI tiers then read them through
    # fontist-rs's face-facts bridge, while the Ruby reference tier yields one
    # path-only row per file.
    #
    # A document's own font folder is **host policy**: Fontist imposes no
    # file-count or size cap on document fonts. A host that confines them
    # applies its own caps (for example 200 files / 256 MB / 512 MB) and
    # passes the admitted files or folder as explicit sources.
    class Catalog
      # A catalog scanning `dirs` (only `.ttf`, `.otf`, `.ttc` and `.otc`
      # files are picked up from directories).
      def self.from_dirs(dirs, **options)
        new(**options).tap do |catalog|
          Array(dirs).each { |dir| catalog.add_dir(dir) }
        end
      end

      # A catalog over explicit files (any extension).
      def self.from_files(files, **options)
        new(**options).tap do |catalog|
          Array(files).each { |file| catalog.add_file(file) }
        end
      end

      # A catalog scanning the platform font folders for an explicit env Hash
      # (see {Fontist::Discovery}); no process environment is read.
      def self.from_env(env = {}, **options)
        dirs = Fontist::Engine.font_dirs(env)["font_dirs"]
        from_dirs(dirs, **options)
      end

      attr_reader :generation

      def initialize(dirs: [], files: [], platform: false, read_faces: false)
        @source_dirs = []
        @source_files = []
        @platform = platform == true
        @read_faces = read_faces == true
        @tracked = []
        @generation = 0
        @platform_available = nil
        self.source_dirs = dirs
        self.source_files = files
      end

      def source_dirs
        @source_dirs.dup
      end

      def source_dirs=(dirs)
        @source_dirs = Array(dirs).map(&:to_s).uniq
      end

      def source_files
        @source_files.dup
      end

      def source_files=(files)
        @source_files = Array(files).map(&:to_s).uniq
      end

      def add_dir(dir)
        dir = dir.to_s
        @source_dirs << dir unless @source_dirs.include?(dir)
        self
      end

      def add_file(file)
        file = file.to_s
        @source_files << file unless @source_files.include?(file)
        self
      end

      def platform_listing?
        @platform
      end

      def set_platform_listing(enabled)
        @platform = enabled == true
        self
      end

      def with_platform_listing
        set_platform_listing(true)
      end

      def read_faces?
        @read_faces
      end

      def read_faces=(enabled)
        @read_faces = enabled == true
      end

      # Rescan every source and return the delta since the previous refresh
      # (a {Fontist::FontReload}). Unchanged files keep their stamps and faces.
      def refresh
        state = Fontist::Engine.catalog_refresh(
          dirs: @source_dirs,
          files: @source_files,
          platform: @platform,
          previous: @tracked,
          generation: @generation,
          with_faces: @read_faces,
        )
        @tracked = state.files
        @generation = state.generation
        @platform_available = state.platform_available
        Fontist::FontReload.new(
          generation: state.generation,
          added: state.added,
          changed: state.changed,
          removed: state.removed,
        )
      end

      # The tracked files in deterministic source order ({CatalogFile}).
      def files
        @tracked.dup
      end

      # The located rows of every tracked file (empty until faces are read
      # with `read_faces: true`).
      def entries
        @tracked.flat_map { |file| Array(file.faces) }
      end

      # The paths of the tracked files in deterministic source order.
      def paths
        @tracked.map(&:path)
      end

      # The stamp of the tracked file at `path`, if tracked (matched by the
      # discovered path or by canonical identity).
      def stamp(path)
        path = path.to_s
        file = @tracked.find { |entry| entry.path == path } ||
          @tracked.find { |entry| entry.key == Discovery.catalog_file_key(path) }
        file&.stamp
      end

      def len
        @tracked.length
      end
      alias size len

      def empty?
        @tracked.empty?
      end

      # Whether the selected tier has a native platform listing source (from
      # the last refresh, or probed when no refresh has run yet).
      def platform_available?
        return @platform_available unless @platform_available.nil?

        Fontist::Discovery.platform_available?
      end

      # Forget the tracked snapshot and generation (a fresh baseline).
      def reset!
        @tracked = []
        @generation = 0
        @platform_available = nil
        self
      end
    end
  end
end
