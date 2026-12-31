require "digest"
require "fileutils"
require "omnizip"
require "tmpdir"

module Fontist
  module Archive
    # Packages the font files of the selected fonts (or formulas) into a
    # zip archive with a manifest.
    class Packer
      def initialize(output, font_names, formula: false,
                     confirmation: "no", no_progress: false,
                     format_spec: nil)
        @output = output
        @font_names = Array(font_names)
        @formula_mode = formula
        @confirmation = confirmation
        @no_progress = no_progress
        @format_spec = format_spec
      end

      def call
        Fontist::RactorSupport.assert_main_ractor!("Fontist archive creation")
        if @font_names.empty?
          raise Error, "Please specify at least one font to archive."
        end

        Dir.mktmpdir("fontist-archive") do |staging|
          formulas = collect_formulas(staging)
          manifest = build_manifest(formulas, staging)
          write_archive(staging, manifest)
        end
        @output
      end

      private

      def collect_formulas(staging)
        selected = {}
        @font_names.each do |name|
          if @formula_mode
            formula = find_formula(name)
            pack_formula(formula, staging, font_name: nil)
            selected[formula.key] = formula
          else
            choose_formulas(name).each do |formula|
              pack_formula(formula, staging, font_name: name)
              selected[formula.key] = formula
            end
          end
        end
        selected.values
      end

      def find_formula(name)
        formula = Formula.find_by_key_or_name(name)
        raise Errors::FormulaNotFoundError, name unless formula

        formula
      end

      def choose_formulas(name)
        candidates = Formula.find_many(name).select do |formula|
          formula.downloadable? && supported_platform?(formula)
        end
        chosen = FormulaPicker.new(name, format_spec: @format_spec)
          .call(candidates)
        raise Errors::MissingFontError, name if chosen.empty?

        chosen
      end

      def supported_platform?(formula)
        return true if formula.platforms.nil? || formula.platforms.empty?

        formula.platforms.any? { |platform| Utils::System.match?(platform) }
      rescue StandardError
        false
      end

      def pack_formula(formula, staging, font_name:)
        location = StagingLocation.new(formula, staging)
        installer = FontInstaller.new(formula, font_name: font_name,
                                                no_progress: @no_progress,
                                                location: location,
                                                format_spec: @format_spec,
                                                confirmation: @confirmation)
        paths = installer.install(confirmation: @confirmation)
        if paths.nil? || paths.empty?
          raise Error, "No fonts found in formula #{formula.key}."
        end
      end

      def build_manifest(formulas, staging)
        entries = formulas.map do |formula|
          build_formula_entry(formula, staging)
        end
        Manifest.build(fonts: @font_names, formulas: entries)
      end

      def build_formula_entry(formula, staging)
        root = Pathname.new(staging)
        files = Dir.glob(root.join(formula.key, "**", "*").to_s)
          .select { |path| File.file?(path) }.sort
        entries = files.map do |path|
          archive_path = Pathname.new(path).relative_path_from(root).to_s
          archive_path = File.join("fonts", archive_path)
          FileEntry.new(path: archive_path,
                        sha256: Digest::SHA256.file(path).to_s,
                        size: File.size(path))
        end
        FormulaEntry.new(key: formula.key, name: formula.name,
                         version: formula.font_version,
                         license_url: formula.license_url, files: entries)
      end

      def write_archive(staging, manifest)
        FileUtils.mkdir_p(File.dirname(File.expand_path(@output)))
        Omnizip::Archive.create(@output) do |archive|
          archive.add_data(Manifest::MANIFEST_NAME, manifest.to_yaml)
          manifest.formulas.each do |formula|
            formula.files.each do |file|
              source = File.join(staging, file.path.delete_prefix("fonts/"))
              archive.add_file(source, file.path)
            end
          end
        end
      end
    end
  end
end
