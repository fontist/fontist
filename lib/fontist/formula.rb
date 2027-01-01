require "lutaml/model"
require "parallel"
require_relative "format_matcher"
require "git"

module Fontist
  # Formula - v5 schema with multi-format font support
  #
  # This class handles formulas with schema_version 5, which supports:
  # - Multiple font formats (TTF, WOFF2, variable fonts)
  # - Format metadata on resources
  # - Variable axes for variable font filtering
  #
  # For v4 formulas, use the migration script to convert to v5 format.
  #
  class Formula < Lutaml::Model::Serializable
    NAMESPACES = RactorSupport.deep_freeze(
      {
        "sil" => "SIL",
        "macos" => "macOS",
      },
    )

    # v5 schema version for multi-format support
    # No default to avoid serialization of v4 formulas
    attribute :schema_version, :integer

    attribute :name, :string
    attribute :path, :string
    attribute :description, :string
    attribute :homepage, :string
    attribute :display_progress_bar, :boolean
    attribute :repository, :string
    attribute :copyright, :string
    attribute :license_url, :string
    attribute :open_license, :string
    attribute :requires_license_agreement, :string
    attribute :spdx_license, :string
    attribute :restrictions, :string, collection: true
    attribute :platforms, :string, collection: true
    attribute :min_fontist, :string
    attribute :digest, :string
    attribute :instructions, :string
    attribute :resources, Resource, collection: true, default: []
    attribute :font_collections, FontCollection, collection: true, default: []
    attribute :fonts, FontModel, collection: true, default: []
    attribute :extract, Extract, collection: true, default: []
    attribute :command, :string
    attribute :import_source, ImportSource, polymorphic: [
      MacosImportSource,
      GoogleImportSource,
      SilImportSource,
      WindowsImportSource,
    ]
    attribute :font_version, :string

    key_value do
      # Only serialize schema_version if it's v5 (5), not for v4 formulas
      map "schema_version", to: :schema_version, render_nil: false,
                            render_default: false
      map "name", to: :name
      map "description", to: :description
      map "homepage", to: :homepage
      map "display_progress_bar", to: :display_progress_bar
      map "repository", to: :repository
      map "platforms", to: :platforms
      map "resources", to: :resources, child_mappings: {
        name: :key,
        source: :source,
        urls: :urls,
        sha256: :sha256,
        file_size: :file_size,
        family: :family,
        files: :files,
        format: :format,
        variable_axes: :variable_axes,
        capability_name: :capability_name,
      }
      map "digest", to: :digest
      map "instructions", to: :instructions
      map "font_collections", to: :font_collections
      map "fonts", to: :fonts
      map "extract", to: :extract, render_nil: false, render_empty: false
      map "min_fontist", to: :min_fontist
      map "copyright", to: :copyright
      map "requires_license_agreement", to: :requires_license_agreement
      map "license_url", to: :license_url
      map "open_license", to: :open_license
      map "spdx_license", to: :spdx_license
      map "restrictions", to: :restrictions
      map "command", to: :command
      map "import_source", to: :import_source, polymorphic: {
        attribute: :type,
        class_map: {
          "macos" => "Fontist::MacosImportSource",
          "google" => "Fontist::GoogleImportSource",
          "sil" => "Fontist::SilImportSource",
          "windows" => "Fontist::WindowsImportSource",
        },
      }
      map "font_version", to: :font_version
    end

    class << self
      def update_formulas_repo
        Update.call
      end

      def all(context: nil)
        Fontist.with_context(context) do
          paths = Dir[Fontist.formulas_path.join("**/*.yml").to_s]

          # Parsing thousands of formula files dominates index rebuilds;
          # worker threads overlap the libyaml C parse, which releases
          # the GVL. The pool is capped like every other fontist pool, so
          # worker counts never scale with host core counts.
          #
          # The parses bypass the shared parse cache: a corpus sweep never
          # hits it (the LRU holds 64 entries against thousands of files),
          # so caching would only evict entries that lookups re-use and
          # pin dozens of parsed formulas in long-lived host processes
          # after the sweep ends
          #
          # A non-main Ractor parses sequentially: the threads of one Ractor
          # share its GVL and do not run in parallel (fontist/fontist#643).
          formulas =
            if RactorSupport.non_main_ractor?
              paths.map { |path| Formula.from_file(path, cache: false) }
            else
              workers = [Parallel.processor_count, 8].min
              Parallel.map(paths, in_threads: workers) do |path|
                Formula.from_file(path, cache: false)
              end
            end.compact

          FormulaCollection.new(formulas)
        end
      end

      def all_keys(context: nil)
        Fontist.with_context(context) do
          Dir[Fontist.formulas_path.join("**/*.yml").to_s].map do |path|
            path.sub("#{Fontist.formulas_path}/", "").sub(".yml", "")
          end
        end
      end

      # Public formula catalog metadata: one entry per formula carrying v6
      # metadata, with its key, display name and FormulaMetadata projection
      # (fontist/formulas#364). Sorted by key.
      def metadata_catalog(context: nil)
        all(context: context).filter_map do |formula|
          metadata = formula.metadata
          next unless metadata.has_metadata

          { key: formula.key.to_s, name: formula.name.to_s,
            metadata: metadata }
        end.sort_by { |entry| entry[:key] }
      end

      def find(font_name, context: nil)
        Fontist.with_context(context) do
          Indexes::FontIndex.lookup_index.load_formulas(font_name).first
        end
      end

      def find_many(font_name, context: nil)
        Fontist.with_context(context) do
          Indexes::FontIndex.lookup_index.load_formulas(font_name)
        end
      end

      # Whether any formula answering to this font name offers a static
      # (non-variable) file. With the static default (fontist/fontist#556),
      # callers use this to decide whether variable files on disk may satisfy
      # a plain request: when statics exist, they must be preferred even if a
      # stale variable install from an older fontist version is present.
      def offers_static_variant?(font_name, context: nil)
        Fontist.with_context(context) do
          find_many(font_name).compact.any? do |formula|
            formula.all_fonts.flat_map(&:styles).any? do |style|
              !style.variable_font?
            end
          end
        rescue Errors::FormulaNotFoundError, Errors::FontIndexCorrupted
          false
        end
      end

      def find_fonts(font_name, context: nil)
        Fontist.with_context(context) do
          formulas = Indexes::FontIndex.lookup_index.load_formulas(font_name)

          formulas.map do |formula|
            formula.all_fonts.select do |f|
              f.name.casecmp?(font_name)
            end
          end.flatten
        end
      end

      def find_styles(font_name, style_name, context: nil)
        Fontist.with_context(context) do
          formulas = Indexes::FontIndex.lookup_index.load_formulas(font_name)

          formulas.map do |formula|
            formula.all_fonts.map do |f|
              f.styles.select do |s|
                f.name.casecmp?(font_name) && s.type.casecmp?(style_name)
              end
            end
          end.flatten
        end
      end

      def find_by_key_or_name(name, context: nil)
        Fontist.with_context(context) do
          find_by_key(name) || find_by_name(name)
        end
      end

      def find_by_key(key, context: nil)
        Fontist.with_context(context) do
          path = Fontist.formulas_path.join("#{key}.yml")
          next unless File.exist?(path)

          from_file(path)
        end
      end

      def find_by_name(name, context: nil)
        Fontist.with_context(context) do
          key = name_to_key(name)

          find_by_key(key)
        end
      end

      def name_to_key(name)
        name.downcase.gsub(" ", "_")
      end

      def find_by_font_file(font_file, context: nil)
        Fontist.with_context(context) do
          key = Indexes::FilenameIndex.lookup_index
            .load_index_formulas(File.basename(font_file))
            .flat_map(&:name)
            .first

          find_by_key(key)
        end
      end

      # The formula owning a font path inside the fontist library: the key is
      # the longest directory prefix of the path that resolves to a formula
      # (fontist/fontist#585).
      def for_installed_path(path, context: nil)
        Fontist.with_context(context) do
          prefix = "#{Fontist.fonts_path}#{File::SEPARATOR}"
          full = path.to_s
          next unless full.start_with?(prefix)

          parts = full.delete_prefix(prefix).split(File::SEPARATOR)
          found = nil
          (parts.size - 1).downto(1) do |depth|
            formula = find_by_key(parts[0, depth].join(File::SEPARATOR))
            if formula
              found = formula
              break
            end
          end
          found
        end
      rescue StandardError
        nil
      end

      def from_file(path, cache: true, context: nil)
        Fontist.with_context(context) do
          unless File.exist?(path)
            raise Fontist::Errors::FormulaNotFoundError,
                  "Formula file not found: #{path}"
          end

          content = File.read(path)

          # Parsing a formula costs ~10-20ms and the same formula is
          # re-read on every lookup, so the parsed instance is memoized
          # (mtime-validated) and shared between callers; treat as
          # read-only. Callers that sweep the whole corpus pass
          # cache: false, since their parses would only thrash the cache
          formula = if cache
                      Fontist::FromFileCache.memoize(path) do
                        from_yaml(content)
                      end
                    else
                      from_yaml(content)
                    end

          formula.tap do |f|
            f.path = path
            f.name = titleize(f.key_from_path) if f.name.nil?
          end
        rescue Lutaml::Model::Error, TypeError, ArgumentError,
               Psych::BadAlias, Psych::SyntaxError => e
          Fontist.ui.error("WARN: Could not load formula #{path}: #{e.message}")
          nil
        end
      end

      def titleize(str)
        str.split("/").map do |part|
          part.tr("_", " ").split.map(&:capitalize).join(" ")
        end.join("/")
      end
    end

    # Whether the formula uses schema version 6: the backward-compatible v5
    # extension carrying per-style font metadata (fontist/formulas#364).
    def v6?
      schema_version == 6
    end

    # Whether the v5 selection model applies: schema version 5 or its
    # backward-compatible extension v6.
    def v5_compatible?
      schema_version == 5 || v6?
    end

    # Check if formula uses v5-compatible schema (multi-format support).
    # Schema version 6 is a backward-compatible extension of v5, so both 5
    # and 6 report true for format and style selection.
    def v5?
      v5_compatible?
    end

    # The public formula metadata projection: schema version and flags plus
    # the metadata-bearing styles in `all_fonts` order, with the schema's
    # snake_case keys and absent/empty fields omitted. Mirrors the public
    # formula-metadata.json catalog contract.
    def metadata
      styles = all_fonts.flat_map(&:styles).filter_map do |style|
        next unless style.v6_metadata?

        attributes = {
          family_name: style.family_name,
          type: style.type,
          font: style.font,
          formats: Array(style.formats),
          variable_axes: Array(style.variable_axes),
          weight: style.weight,
          unicode: style.unicode,
          opentype_features: Array(style.opentype_features),
          color_formats: Array(style.color_formats),
          axes: Array(style.axes),
          named_instances: Array(style.named_instances),
          fs_type: style.fs_type,
          embedding: Array(style.embedding),
        }
        attributes[:variable_font] = true if style.variable_font?
        FormulaMetadataStyle.new(attributes)
      end

      FormulaMetadata.new(
        schema_version: schema_version,
        v5_compatible: v5_compatible?,
        has_metadata: styles.any?,
        styles: styles,
      )
    end

    # Formats of the style files, as recorded or read from file extensions.
    # Archive resources often carry no format of their own.
    def style_formats
      fonts.flat_map(&:styles).flat_map do |style|
        extension = File.extname(style.font.to_s).delete(".").downcase
        Array(style.formats) + [extension]
      end.reject(&:empty?).uniq
    end

    # Whether a resource offers a format, falling back to the style files
    # when the resource records none.
    def resource_offers_format?(resource, format)
      return resource.format == format if resource.format

      style_formats.include?(format)
    end

    # Get the effective schema version (default to 4 if not set)
    def effective_schema_version
      schema_version || 4
    end

    # Filter resources based on format specification
    def matching_resources(format_spec)
      return resources if format_spec.nil?

      FormatMatcher.new(format_spec).filter_resources(resources)
    end

    def manual?
      !downloadable?
    end

    def downloadable?
      !resources.nil? && !resources.empty?
    end

    # The polymorphic list admits an instance of the declared base class
    # itself (lutaml-model#1308); a formula's import source is only ever one
    # of the import source classes, so the restriction is made here.
    def validate(register: Lutaml::Model::Config.default_register)
      errors = super
      attribute = self.class.attributes[:import_source]
      listed = attribute.options[:polymorphic]
      return errors if import_source.nil? ||
        listed.any? { |klass| klass.is_a?(Class) && import_source.is_a?(klass) }

      errors << Lutaml::Model::PolymorphicError.new(import_source, attribute.options, ImportSource)
    end

    def macos_import?
      import_source.is_a?(MacosImportSource)
    end

    def google_import?
      import_source.is_a?(GoogleImportSource)
    end

    def sil_import?
      import_source.is_a?(SilImportSource)
    end

    def windows_import?
      import_source.is_a?(WindowsImportSource)
    end

    def manual_formula?
      import_source.nil?
    end

    def windows_fod?
      source == "windows_fod" && platforms&.any? { |p| p == "windows" || p.start_with?("windows-") }
    end

    def compatible_with_current_platform?
      return true unless macos_import?

      current_macos = Utils::System.macos_version
      return true unless current_macos

      import_source.compatible_with_macos?(current_macos)
    end

    def source
      return nil if resources.empty?

      resources.first.source
    end

    def compatible_with_platform?(platform = nil)
      target = platform || Utils::System.user_os.to_s

      # No platform restrictions = compatible with all
      return true if platforms.nil? || platforms.empty?

      # Check if platform matches - support both exact matches and prefixed matches
      platform_matches = platforms.any? do |p|
        p == target || p.start_with?("#{target}-")
      end

      return false unless platform_matches

      # For macOS platform-tagged formulas, check framework support
      if target == "macos" && macos_import?
        current_macos = Utils::System.macos_version
        return true unless current_macos

        # Check if framework exists for this macOS version
        framework = Utils::System.catalog_version_for_macos
        if framework.nil?
          raise Errors::UnsupportedMacOSVersionError.new(
            current_macos,
            MacosFrameworkMetadata.metadata,
          )
        end

        return import_source.compatible_with_macos?(current_macos)
      end

      true
    end

    def platform_restriction_message
      return nil if compatible_with_platform?

      current = Utils::System.user_os

      message = "Font '#{name}' is only available for: #{platforms.join(', ')}. "
      message += "Your current platform is: #{current}."

      if current == :macos && macos_import?
        current_version = Utils::System.macos_version
        if current_version
          message += " Your macOS version is: #{current_version}."
        end

        min_version = import_source.min_macos_version
        max_version = import_source.max_macos_version

        if min_version && max_version
          message += " This font requires macOS #{min_version} to #{max_version}."
        elsif min_version
          message += " This font requires macOS #{min_version} or later."
        elsif max_version
          message += " This font requires macOS #{max_version} or earlier."
        end
      end

      "#{message} This font cannot be installed on your system."
    end

    def requires_system_installation?
      source == "apple_cdn" && platforms&.include?("macos")
    end

    def key
      @key ||= key_from_path
    end

    def key_from_path
      return "" unless @path

      escaped = Regexp.escape("#{Fontist.formulas_path}/")
      @path.sub(Regexp.new("^#{escaped}"), "").sub(/\.yml$/, "").to_s
    end

    def license
      open_license || requires_license_agreement
    end

    def license_required?
      requires_license_agreement ? true : false
    end

    # License classification for selection and display (fontist/fontist#337).
    # v5 formulas carry either open_license (openly licensed) or
    # requires_license_agreement (the user accepts the license, typically
    # proprietary); spdx_license names the license when known.
    def open_licensed?
      !open_license.to_s.strip.empty?
    end

    def proprietary?
      !requires_license_agreement.to_s.strip.empty?
    end

    def license_type
      return :open if open_licensed?
      return :proprietary if proprietary?

      :unknown
    end

    # Whether a requested license selector matches this formula: "open",
    # "proprietary" (or "restricted"/"commercial"), or an SPDX identifier.
    # An SPDX identifier without the -RFN/-no-RFN suffix matches both.
    def matches_license?(requested)
      wanted = requested.to_s.strip.downcase
      return false if wanted.empty?
      return open_licensed? if wanted == "open"
      if %w[proprietary restricted commercial].include?(wanted)
        return proprietary?
      end
      return false unless spdx_license

      spdx_names.include?(wanted)
    end

    def spdx_names
      base = spdx_license.to_s.strip.downcase
      return [] if base.empty?

      stripped = base.sub(/-no-rfn\z/, "").sub(/-rfn\z/, "")
      [base, stripped].uniq
    end

    def license_label
      case license_type
      when :open
        spdx_license ? "open (#{spdx_license})" : "open"
      when :proprietary
        "proprietary"
      else
        "unknown"
      end
    end

    # Whether the formula marks this font version as restricted
    # (fontist/fontist#218): restricted versions are only chosen when the
    # user asks for the version or allows restricted formulas.
    def restricted?
      Array(restrictions).any? { |r| !r.to_s.strip.empty? }
    end

    def restriction_label
      return nil unless restricted?

      Array(restrictions).map(&:to_s).join(", ")
    end

    def licensed_for_current_platform?
      return false unless platforms && !platforms.empty?

      current_os = Utils::System.user_os.to_s
      platforms.any? { |p| p == current_os || p.start_with?("#{current_os}-") }
    end

    def file_size
      return nil if resources.nil? || resources.empty?

      resources.first.file_size
    end

    def font_by_name(name)
      all_fonts.find do |font|
        font.name.casecmp?(name)
      end
    end

    def fonts_by_name(name)
      all_fonts.select do |font|
        font.name.casecmp?(name)
      end
    end

    def all_fonts
      Array(fonts) + collection_fonts
    end

    # Declared font relationships in this formula:
    # [{ family: "D050000L", relationships: FontRelationships }]
    def font_relationships
      all_fonts.filter_map do |font|
        rel = font.relationships
        next if rel.nil? || rel.empty?

        { family: font.name, relationships: rel }
      end
    end

    def collection_fonts
      Array(font_collections).flat_map do |c|
        c.fonts.flat_map do |f|
          f.styles.each do |s|
            s.font = c.filename
            s.source_font = c.source_filename
          end
          f
        end
      end
    end

    def style_override(font)
      all_fonts
        .map(&:styles)
        .flatten
        .detect { |s| s.family_name == font }&.override || {}
    end
  end

  # FormulaCollection holds multiple formulas
  class FormulaCollection < Lutaml::Model::Collection
    instances :formulas, Formula

    key_value do
      map "name", to: :name
      map "formula", to: :formula
    end
  end
end
