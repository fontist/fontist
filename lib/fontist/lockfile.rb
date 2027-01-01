# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "git"
require "lutaml/model"
require "fontisan"

# The BinData Ractor shims must be in place before a worker Ractor parses
# a font (fontist/fontist#643).
if defined?(Fontist::RactorSupport)
  Fontist::RactorSupport.apply_third_party_shims!
end

module Fontist
  class LockfileResource < Lutaml::Model::Serializable
    attribute :name, :string
    attribute :source, :string
    attribute :urls, :string, collection: true, default: []
    attribute :sha256, :string
    attribute :file_size, :integer
    attribute :format, :string
    attribute :family, :string
    attribute :files, :string, collection: true, default: []
    attribute :variable_axes, :string, collection: true, default: []

    key_value do
      map "name", to: :name
      map "source", to: :source, render_nil: false
      map "urls", to: :urls, render_empty: true
      map "sha256", to: :sha256, render_nil: false
      map "file_size", to: :file_size, render_nil: false
      map "format", to: :format, render_nil: false
      map "family", to: :family, render_nil: false
      map "files", to: :files, render_empty: true
      map "variable_axes", to: :variable_axes, render_empty: true
    end
  end

  class LockfileStyle < Lutaml::Model::Serializable
    attribute :family_name, :string
    attribute :type, :string
    attribute :full_name, :string
    attribute :post_script_name, :string
    attribute :version, :string
    attribute :copyright, :string
    attribute :font, :string
    attribute :source_font, :string
    attribute :source_resource, :string
    attribute :formats, :string, collection: true, default: []
    attribute :variable_font, :boolean, default: false
    attribute :variable_axes, :string, collection: true, default: []
    attribute :embedding, :string, collection: true, default: []
    attribute :fs_type, :integer, default: 0
    attribute :file_sha256, :string

    key_value do
      map "family_name", to: :family_name
      map "type", to: :type
      map "full_name", to: :full_name, render_nil: false
      map "post_script_name", to: :post_script_name, render_nil: false
      map "version", to: :version, render_nil: false
      map "copyright", to: :copyright, render_nil: false
      map "font", to: :font
      map "source_font", to: :source_font, render_nil: false
      map "source_resource", to: :source_resource, render_nil: false
      map "formats", to: :formats, render_empty: true
      map "variable_font", to: :variable_font, render_default: true
      map "variable_axes", to: :variable_axes, render_empty: true
      map "embedding", to: :embedding, render_empty: true
      map "fs_type", to: :fs_type, render_default: true
      map "file_sha256", to: :file_sha256, render_nil: false
    end
  end

  class LockfileFont < Lutaml::Model::Serializable
    attribute :name, :string
    attribute :styles, LockfileStyle, collection: true, default: []

    key_value do
      map "name", to: :name
      map "styles", to: :styles, render_empty: true
    end
  end

  class LockfileFormula < Lutaml::Model::Serializable
    attribute :key, :string
    attribute :name, :string
    attribute :description, :string
    attribute :homepage, :string
    attribute :repository, :string
    attribute :license_category, :string
    attribute :spdx_license, :string
    attribute :rfn, :string
    attribute :license_url, :string
    attribute :license_text, :string
    attribute :copyright, :string
    attribute :font_version, :string
    attribute :digest, :string
    attribute :sources, :string, collection: true, default: []
    attribute :platforms, :string, collection: true, default: []
    attribute :resources, LockfileResource, collection: true, default: []
    attribute :fonts, LockfileFont, collection: true, default: []

    key_value do
      map "key", to: :key
      map "name", to: :name
      map "description", to: :description, render_nil: false
      map "homepage", to: :homepage, render_nil: false
      map "repository", to: :repository, render_nil: false
      map "license_category", to: :license_category
      map "spdx_license", to: :spdx_license, render_nil: false
      map "rfn", to: :rfn
      map "license_url", to: :license_url, render_nil: false
      map "license_text", to: :license_text, render_nil: false
      map "copyright", to: :copyright, render_nil: false
      map "font_version", to: :font_version, render_nil: false
      map "digest", to: :digest, render_nil: false
      map "sources", to: :sources, render_empty: true
      map "platforms", to: :platforms, render_empty: true
      map "resources", to: :resources, render_empty: true
      map "fonts", to: :fonts, render_empty: true
    end

    def version_label
      font_version.to_s.strip.empty? ? "unknown" : font_version
    end
  end

  # Deterministic lockfile of the fonts a formula/family set resolves to:
  # formula repository commit, resource URLs and SHA-256 checksums, selected
  # styles/files, license category, provenance, OS/2 fsType bits and RFN
  # flags. No timestamps or machine-local paths are recorded so the same
  # inputs always serialise to the same bytes.
  class Lockfile < Lutaml::Model::Serializable
    SCHEMA_VERSION = 1

    attribute :schema_version, :integer, default: SCHEMA_VERSION
    attribute :formula_repo_commit, :string
    attribute :formulas, LockfileFormula, collection: true, default: []

    key_value do
      map "schema_version", to: :schema_version, render_default: true
      map "formula_repo_commit", to: :formula_repo_commit, render_nil: false
      map "formulas", to: :formulas, render_empty: true
    end

    class << self
      # Build a lockfile for font/family names or formula keys. With
      # installed: true, installed font files supply the actual OS/2 fsType
      # and SHA-256; with no names, every formula owning an installed font
      # is included.
      def build(names = [], formulas: false, installed: false,
                formula_repo_commit: nil)
        names = Array(names).map(&:to_s).reject(&:empty?)
        entries = resolve_entries(names, formulas_mode: formulas,
                                         installed: installed)
        commit = formula_repo_commit || detect_formula_repo_commit
        new(
          schema_version: SCHEMA_VERSION,
          formula_repo_commit: commit,
          formulas: entries,
        )
      end

      # Lockfile for a single Formula object (used by policy enforcement
      # during installation, where the formula is already resolved).
      def build_for_formula(formula, font_name: nil, installed: false,
                            formula_repo_commit: nil)
        font_names = nil
        if font_name
          matched = formula.all_fonts.select do |font|
            font.name.to_s.casecmp?(font_name.to_s)
          end
          font_names = matched.map(&:name).uniq unless matched.empty?
        end
        entry = build_formula_entry(formula, font_names, installed: installed)
        new(
          schema_version: SCHEMA_VERSION,
          formula_repo_commit: formula_repo_commit ||
            detect_formula_repo_commit,
          formulas: [entry],
        )
      end

      def write(names, path, formulas: false, installed: false, format: nil,
                formula_repo_commit: nil)
        lockfile = build(names, formulas: formulas, installed: installed,
                                formula_repo_commit: formula_repo_commit)
        format ||= format_for_path(path)
        FileUtils.mkdir_p(File.dirname(File.expand_path(path)))
        File.write(path, serialize(lockfile, format: format))
        lockfile
      end

      def serialize(lockfile, format: :json)
        if format.to_sym == :yaml
          lockfile.to_yaml
        else
          "#{Fontist::JSON.pretty(lockfile.to_hash)}\n"
        end
      end

      def format_for_path(path)
        if %w[.yml
              .yaml].include?(File.extname(path.to_s).downcase)
          :yaml
        else
          :json
        end
      end

      def from_file(path)
        content = File.read(path)
        lockfile =
          if format_for_path(path) == :yaml
            from_yaml(content)
          else
            from_json(content)
          end
        lockfile.validate!
      rescue StandardError => e
        raise e if e.is_a?(Fontist::Errors::InvalidLockfileError)

        raise Fontist::Errors::InvalidLockfileError,
              "Lockfile could not be read: #{e.message}"
      end

      def verify(lockfile_or_path, installed: false,
                 ignore_repo_commit: false)
        lockfile = coerce_lockfile(lockfile_or_path)
        issues = []

        unless ignore_repo_commit || lockfile.formula_repo_commit.to_s.empty?
          current_commit = detect_formula_repo_commit
          if current_commit != lockfile.formula_repo_commit
            issues << LockfileIssue.new(
              path: "formula_repo_commit",
              expected: lockfile.formula_repo_commit,
              actual: current_commit,
            )
          end
        end

        lockfile.formulas.each do |locked|
          formula = load_formula(locked.key)
          unless formula
            issues << LockfileIssue.new(
              path: "formulas.#{locked.key}",
              expected: "present",
              actual: "missing",
            )
            next
          end

          font_names = Array(locked.fonts).map(&:name)
          current = build_formula_entry(formula, font_names,
                                        installed: installed)
          diff_hashes(locked.to_hash, current.to_hash,
                      "formulas.#{locked.key}", issues)
        end

        LockfileVerification.new(issues: issues)
      end

      def detect_formula_repo_commit
        repo_path = Fontist.formulas_repo_path
        return nil unless File.exist?(repo_path.join(".git"))

        Git.open(repo_path.to_s).rev_parse("HEAD").to_s
      rescue StandardError
        nil
      end

      private

      def coerce_lockfile(lockfile_or_path)
        if lockfile_or_path.is_a?(Lockfile)
          lockfile_or_path.validate!
        else
          from_file(lockfile_or_path)
        end
      end

      def resolve_entries(names, formulas_mode:, installed:)
        entries = {}
        if names.empty?
          unless installed
            raise Fontist::Errors::ComplianceError,
                  "Please specify at least one font or formula."
          end

          keys = installed_formula_keys
          if keys.empty?
            raise Fontist::Errors::ComplianceError,
                  "No installed fonts were found."
          end

          keys.each do |key|
            formula = load_formula(key)
            next unless formula

            entries[formula.key] = { formula: formula, font_names: nil }
          end
        else
          names.each do |name|
            selections = resolve_name(name, formulas_mode: formulas_mode)
            if selections.empty?
              raise Fontist::Errors::UnsupportedFontError.new(name)
            end

            selections.each do |formula, font_names|
              merge_entry(entries, formula, font_names)
            end
          end
        end

        entries.values.sort_by do |entry|
          entry[:formula].key.to_s
        end.map do |entry|
          build_formula_entry(entry[:formula], entry[:font_names],
                              installed: installed)
        end
      end

      def merge_entry(entries, formula, font_names)
        key = formula.key.to_s
        if entries.key?(key)
          existing = entries[key][:font_names]
          entries[key][:font_names] =
            if existing.nil? || font_names.nil?
              nil
            else
              (existing + font_names).uniq
            end
        else
          entries[key] = { formula: formula, font_names: font_names }
        end
      end

      def resolve_name(name, formulas_mode:)
        if formulas_mode
          keyed = exact_formula_key?(name) ? Formula.find_by_key(name) : nil
          return [[keyed, nil]] if keyed

          candidates = Formula.find_many(name)
          named = candidates.select do |formula|
            formula.name.to_s.casecmp?(name)
          end
          chosen = named.empty? ? candidates : named
          return chosen.map { |formula| [formula, nil] } unless chosen.empty?

          formula = Formula.find_by_key_or_name(name)
          return formula ? [[formula, nil]] : []
        end

        if exact_formula_key?(name)
          keyed = Formula.find_by_key(name)
          return [[keyed, nil]] if keyed
        end

        candidates = Formula.find_many(name)
        selected = candidates.filter_map do |formula|
          names = matching_font_names(formula, name)
          if !names.empty?
            [formula, names]
          elsif formula.name.to_s.casecmp?(name)
            [formula, nil]
          end
        end
        return selected unless selected.empty?

        formula = Formula.find_by_key_or_name(name)
        return [] unless formula

        names = matching_font_names(formula, name)
        [[formula, names.empty? ? nil : names]]
      end

      def exact_formula_key?(name)
        return false if name.to_s.empty?

        base = Fontist.formulas_path.to_s
        full = File.join(base, "#{name}.yml")
        return false unless File.file?(full)

        dir = File.dirname(full)
        Dir.children(dir).include?(File.basename(full))
      rescue SystemCallError
        false
      end

      def matching_font_names(formula, name)
        formula.all_fonts.select do |font|
          font.name.to_s.casecmp?(name)
        end.map(&:name).uniq
      end

      def installed_formula_keys
        root = Fontist.fonts_path
        return [] unless root.exist?

        patterns = Fontist::Utils.font_file_patterns(root.join("**").to_s)
        patterns.flat_map { |pattern| Dir.glob(pattern) }
          .filter_map { |path| Formula.for_installed_path(path)&.key }
          .uniq.sort
      end

      def load_formula(key)
        path = Fontist.formulas_path.join("#{key}.yml")
        return nil unless File.exist?(path)

        Formula.from_file(path, cache: false)
      end

      def build_formula_entry(formula, font_names, installed:)
        selected_fonts =
          if font_names.nil?
            formula.all_fonts
          else
            formula.all_fonts.select do |font|
              font_names.any? { |name| font.name.to_s.casecmp?(name) }
            end
          end

        resources = []
        fonts = selected_fonts
          .sort_by { |font| [font.name.to_s.downcase, font.name.to_s] }
          .filter_map do |font|
            styles = build_styles(formula, font, installed, resources)
            next if styles.empty?

            LockfileFont.new(name: font.name, styles: styles)
          end

        if resources.empty? && !Array(formula.resources).empty?
          resources = Array(formula.resources)
        end
        resources = resources.compact
          .uniq { |resource| resource.name.to_s }
          .sort_by do |resource|
          [resource.name.to_s.downcase,
           resource.name.to_s]
        end

        LockfileFormula.new(
          key: formula.key.to_s,
          name: formula.name,
          description: formula.description,
          homepage: formula.homepage,
          repository: formula.repository,
          license_category: Licenses.license_category(formula),
          spdx_license: Licenses.spdx_license(formula),
          rfn: Licenses.rfn_flag_for(formula),
          license_url: formula.license_url,
          license_text: formula.license,
          copyright: formula.copyright,
          font_version: formula.font_version,
          digest: formula.digest,
          sources: resource_sources(resources),
          platforms: Array(formula.platforms),
          resources: resources.map { |resource| build_resource(resource) },
          fonts: fonts,
        )
      end

      def build_styles(formula, font, installed, resources)
        Array(font.styles)
          .sort_by { |style| [style.type.to_s.downcase, style.font.to_s] }
          .map do |style|
            file = installed ? installed_file_for(formula, style) : nil
            fs_type, embedding, file_sha256 = resolve_style_fs(formula, style,
                                                               file)
            resource = resource_for_style(formula, style, font)
            resources << resource if resource
            build_style(style, fs_type, embedding, file_sha256)
          end
      end

      def build_style(style, fs_type, embedding, file_sha256)
        LockfileStyle.new(
          family_name: style.family_name,
          type: style.type,
          full_name: style.full_name,
          post_script_name: style.post_script_name,
          version: style.version,
          copyright: style.copyright,
          font: style.font,
          source_font: style.source_font,
          source_resource: style.source_resource,
          formats: Array(style.formats),
          variable_font: style.variable_font?,
          variable_axes: Array(style.variable_axes),
          embedding: embedding,
          fs_type: fs_type,
          file_sha256: file_sha256,
        )
      end

      def resolve_style_fs(_formula, style, installed_file)
        formula_fs = if style.respond_to?(:fs_type) && !style.fs_type.nil?
                       style.fs_type.to_i
                     else
                       Licenses.fs_type_from_embedding(style.embedding)
                     end
        formula_embedding = embedding_for_style(formula_fs, style)
        return [formula_fs, formula_embedding, nil] unless installed_file

        file_sha = Digest::SHA256.file(installed_file).hexdigest
        actual_fs = read_fs_type(installed_file)
        if actual_fs
          [actual_fs, Licenses.embedding_labels(actual_fs), file_sha]
        else
          [formula_fs, formula_embedding, file_sha]
        end
      end

      def embedding_for_style(fs_type, style)
        labels = Licenses.embedding_labels(fs_type)
        return labels unless labels.empty? && Array(style.embedding).any?

        Array(style.embedding).map do |label|
          Licenses.canonical_embedding_label(label)
        end
      end

      def read_fs_type(path)
        font = Fontisan::FontLoader.load(path.to_s, mode: :metadata,
                                                    lazy: true)
        os2 = font.table(Fontisan::Constants::OS2_TAG)
        value = os2&.fs_type
        value&.to_i
      rescue StandardError
        nil
      ensure
        font.close if font.respond_to?(:close)
      end

      def installed_file_for(formula, style)
        return nil if style.font.to_s.empty?

        candidate = Fontist.fonts_path.join(formula.key.to_s, style.font.to_s)
        candidate.file? ? candidate.to_s : nil
      end

      def resource_for_style(formula, style, font)
        named = style.source_resource &&
          Array(formula.resources).find do |resource|
            resource.name.to_s == style.source_resource.to_s
          end
        return named if named

        names = [style.font, style.source_font].compact
          .map { |name| File.basename(name.to_s) }
        by_file = Array(formula.resources).find do |resource|
          Array(resource.files).any? do |file|
            names.include?(File.basename(file.to_s))
          end
        end
        return by_file if by_file

        by_family = Array(formula.resources).find do |resource|
          resource.family&.to_s&.casecmp?(font.name.to_s)
        end
        return by_family if by_family

        by_format = Array(style.formats).filter_map do |format|
          Array(formula.resources).find do |resource|
            resource.format.to_s.casecmp?(format.to_s)
          end
        end.first
        by_format || Array(formula.resources).first
      end

      def build_resource(resource)
        LockfileResource.new(
          name: resource.name,
          source: resource.source,
          urls: Array(resource.urls),
          sha256: resource.sha256,
          file_size: resource.file_size,
          format: resource.format,
          family: resource.family,
          files: Array(resource.files),
          variable_axes: Array(resource.variable_axes),
        )
      end

      def resource_sources(resources)
        sources = resources.map do |resource|
          source = resource.source.to_s.strip
          source.empty? ? "archive" : source
        end.uniq.sort
        sources.empty? ? ["manual"] : sources
      end

      def diff_hashes(expected, actual, path, issues)
        if expected.is_a?(Hash)
          expected.each do |key, value|
            actual_value = actual.is_a?(Hash) ? actual[key] : nil
            diff_hashes(value, actual_value, "#{path}.#{key}", issues)
          end
        elsif expected.is_a?(Array)
          return if expected == actual

          if actual.is_a?(Array) && expected.size == actual.size &&
              expected.all?(Hash) &&
              actual.all?(Hash)
            expected.each_with_index do |item, index|
              diff_hashes(item, actual[index], "#{path}[#{index}]", issues)
            end
          else
            issues << LockfileIssue.new(path: path, expected: expected,
                                        actual: actual)
          end
        elsif expected != actual
          issues << LockfileIssue.new(path: path, expected: expected,
                                      actual: actual)
        end
      end
    end

    def validate!
      unless schema_version == SCHEMA_VERSION
        raise Fontist::Errors::InvalidLockfileError,
              "Unsupported lockfile schema version: #{schema_version}. " \
              "Supported: #{SCHEMA_VERSION}."
      end
      self
    end

    def verify(installed: false, ignore_repo_commit: false)
      self.class.verify(self, installed: installed,
                              ignore_repo_commit: ignore_repo_commit)
    end
  end

  # One mismatch found while verifying a lockfile.
  class LockfileIssue
    attr_reader :path, :expected, :actual

    def initialize(path:, expected:, actual:)
      @path = path
      @expected = expected
      @actual = actual
    end

    def message
      "#{path}: expected #{expected.inspect}, got #{actual.inspect}"
    end
  end

  class LockfileVerification
    attr_reader :issues

    def initialize(issues: [])
      @issues = issues
    end

    def ok?
      issues.empty?
    end

    def summary
      if ok?
        "Lockfile is consistent."
      else
        "#{issues.size} mismatch(es) found."
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
