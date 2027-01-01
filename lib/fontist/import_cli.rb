module Fontist
  class ImportCLI < Thor
    include CLI::ClassOptions

    desc "google", "Import Google fonts"
    option :source_path,
           type: :string,
           desc: "Path to checked-out google/fonts repository"
    option :output_path,
           type: :string,
           desc: "Output path for generated formulas (default: ./Formulas/google)"
    option :font_name,
           type: :string, aliases: %i[f font_family],
           desc: "Import specific font family by name"
    option :force,
           type: :boolean,
           desc: "Overwrite existing formulas"
    option :verbose,
           type: :boolean, aliases: :v,
           desc: "Enable verbose output"
    option :import_cache,
           type: :string,
           desc: "Directory for import cache (default: ~/.fontist/import_cache)"
    option :schema_version,
           type: :numeric,
           default: 4,
           desc: "Formula schema version (4, 5 or 6); v6 adds style metadata."

    def google
      handle_class_options(options)

      # Support both --font-name and --font-family (backward compatibility)
      font_name = options[:font_name] || options[:font_family]

      importer = Fontist::Import::GoogleFontsImporter.new(
        source_path: options[:source_path],
        output_path: options[:output_path],
        font_family: font_name,
        force: options[:force],
        verbose: options[:verbose],
        import_cache: options[:import_cache],
        schema_version: options[:schema_version],
      )

      result = importer.import

      # Report results only in non-verbose mode (verbose mode already has rich summary)
      unless options[:verbose]
        Fontist.ui.success("Import completed")
        Fontist.ui.say("  Successful: #{result[:successful]}")
        Fontist.ui.say("  Skipped: #{result[:skipped]}") if result[:skipped]&.positive?
        Fontist.ui.say("  Overwritten: #{result[:overwritten]}") if result[:overwritten]&.positive?
        Fontist.ui.say("  Failed: #{result[:failed]}") if result[:failed]&.positive?
        Fontist.ui.say("  Duration: #{format_duration(result[:duration])}")
      end

      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      Fontist.ui.error(e.backtrace.join("\n")) if options[:verbose]
      Fontist::CLI::STATUS_UNKNOWN_ERROR
    end

    desc "macos", "Import macOS supplementary fonts"
    option :plist,
           type: :string,
           desc: "Path to macOS font catalog XML (e.g., com_apple_MobileAsset_Font8.xml)"
    option :output_path,
           type: :string,
           desc: "Output directory for generated formulas (default: formulas/macos)"
    option :formulas_dir,
           type: :string,
           desc: "DEPRECATED: Use --output-path instead"
    option :font_name,
           type: :string, aliases: :f,
           desc: "Import specific font by name (optional)"
    option :force,
           type: :boolean,
           desc: "Overwrite existing formulas"
    option :verbose,
           type: :boolean, aliases: :v,
           desc: "Enable verbose output"
    option :import_cache,
           type: :string,
           desc: "Directory for import cache (default: ~/.fontist/import_cache)"
    option :schema_version,
           type: :numeric,
           default: 4,
           desc: "Formula schema version (4, 5 or 6); v6 adds style metadata."

    def macos
      handle_class_options(options)

      # Handle deprecated formulas_dir option
      output_dir = if options[:formulas_dir] && !options[:output_path]
                     Fontist.ui.error("DEPRECATED: --formulas-dir is deprecated, use --output-path instead")
                     options[:formulas_dir]
                   else
                     options[:output_path]
                   end

      plist_path = options[:plist] || detect_latest_catalog
      force = options[:force]
      verbose = options[:verbose]
      font_name = options[:font_name]

      Import::MacosImporter.new(
        plist_path,
        formulas_dir: output_dir,
        font_name: font_name,
        force: force,
        verbose: verbose,
        import_cache: options[:import_cache],
        schema_version: options[:schema_version],
      ).call

      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      Fontist.ui.error(e.backtrace.join("\n")) if options[:verbose]
      CLI::STATUS_UNKNOWN_ERROR
    end

    desc "windows", "Import Windows font extension packs (Features on Demand)"
    option :output_path,
           type: :string,
           desc: "Output directory for generated formulas " \
                 "(default: formulas/windows)"

    def windows
      handle_class_options(options)

      Import::Windows.new(formulas_dir: options[:output_path]).call

      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      CLI::STATUS_UNKNOWN_ERROR
    end

    desc "sil", "Import formulas from SIL International"
    option :output_path,
           type: :string,
           desc: "Output directory for generated formulas (default: ~/.fontist/versions/v5/formulas/Formulas/sil)"
    option :font_name,
           type: :string, aliases: :f,
           desc: "Import specific font by name (optional)"
    option :force,
           type: :boolean,
           desc: "Overwrite existing formulas"
    option :verbose,
           type: :boolean, aliases: :v,
           desc: "Enable verbose output"
    option :import_cache,
           type: :string,
           desc: "Directory for import cache (default: ~/.fontist/import_cache)"
    option :schema_version,
           type: :numeric,
           default: 4,
           desc: "Formula schema version (4, 5 or 6); v6 adds style metadata."

    def sil
      handle_class_options(options)

      importer = Fontist::Import::SilImporter.new(
        output_path: options[:output_path],
        font_name: options[:font_name],
        force: options[:force],
        verbose: options[:verbose],
        import_cache: options[:import_cache],
        schema_version: options[:schema_version],
      )

      result = importer.call
      return CLI::STATUS_UNKNOWN_ERROR if result[:no_fonts_found]

      # Report results only in non-verbose mode (verbose mode already has rich summary)
      unless options[:verbose]
        Fontist.ui.success("Import completed")
        Fontist.ui.say("  Successful: #{result[:successful]}")
        Fontist.ui.say("  Skipped: #{result[:skipped]}") if result[:skipped]&.positive?
        Fontist.ui.say("  Overwritten: #{result[:overwritten]}") if result[:overwritten]&.positive?
        Fontist.ui.say("  Failed: #{result[:failed]}") if result[:failed]&.positive?
        Fontist.ui.say("  Duration: #{format_duration(result[:duration])}")
      end

      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      Fontist.ui.error(e.backtrace.join("\n")) if options[:verbose]
      Fontist::CLI::STATUS_UNKNOWN_ERROR
    end

    desc "lomt", "Import fonts from The League of Moveable Type"
    option :output_path,
           type: :string,
           desc: "Output directory for generated formulas (default: formulas/lomt)"
    option :font_name,
           type: :string, aliases: :f,
           desc: "Import specific font by name (optional)"
    option :force,
           type: :boolean,
           desc: "Overwrite existing formulas"
    option :verbose,
           type: :boolean, aliases: :v,
           desc: "Enable verbose output"
    option :import_cache,
           type: :string,
           desc: "Directory for import cache (default: ~/.fontist/import_cache)"
    option :schema_version,
           type: :numeric,
           default: 5,
           desc: "Formula schema version (default: 5; 6 adds style metadata)"
    def lomt
      handle_class_options(options)

      importer = Fontist::Import::LomtImporter.new(
        output_path: options[:output_path],
        font_name: options[:font_name],
        force: options[:force],
        verbose: options[:verbose],
        import_cache: options[:import_cache],
        schema_version: options[:schema_version],
      )
      result = importer.call
      return CLI::STATUS_NON_SUPPORTED_FONT_ERROR if result[:no_fonts_found]

      report_import_result(result)
      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      Fontist.ui.error(e.backtrace.join("\n")) if options[:verbose]
      Fontist::CLI::STATUS_UNKNOWN_ERROR
    end

    desc "fontsquirrel", "Import fonts from FontSquirrel"
    option :output_path,
           type: :string,
           desc: "Output directory for generated formulas (default: formulas/fontsquirrel)"
    option :font_name,
           type: :string, aliases: :f,
           desc: "Import fonts whose name matches (optional)"
    option :classification,
           type: :string,
           desc: "Only import this FontSquirrel classification (e.g. 'Sans Serif')"
    option :license,
           type: :string, default: "open",
           desc: "License filter: open (archives with an open license) or any"
    option :force,
           type: :boolean,
           desc: "Overwrite existing formulas"
    option :verbose,
           type: :boolean, aliases: :v,
           desc: "Enable verbose output"
    option :import_cache,
           type: :string,
           desc: "Directory for import cache (default: ~/.fontist/import_cache)"
    option :schema_version,
           type: :numeric,
           default: 5,
           desc: "Formula schema version (default: 5; 6 adds style metadata)"
    def fontsquirrel
      handle_class_options(options)

      importer = Fontist::Import::FontsquirrelImporter.new(
        output_path: options[:output_path],
        font_name: options[:font_name],
        classification: options[:classification],
        license: options[:license],
        force: options[:force],
        verbose: options[:verbose],
        import_cache: options[:import_cache],
        schema_version: options[:schema_version],
      )
      result = importer.call
      return CLI::STATUS_NON_SUPPORTED_FONT_ERROR if result[:no_fonts_found]

      report_import_result(result)
      CLI::STATUS_SUCCESS
    rescue StandardError => e
      Fontist.ui.error("Import error: #{e.message}")
      Fontist.ui.error(e.backtrace.join("\n")) if options[:verbose]
      Fontist::CLI::STATUS_UNKNOWN_ERROR
    end

    private

    def report_import_result(result)
      return if options[:verbose]

      Fontist.ui.success("Import completed")
      Fontist.ui.say("  Successful: #{result[:successful]}")
      if result[:skipped]&.positive?
        Fontist.ui.say("  Skipped: #{result[:skipped]}")
      end
      if result[:failed]&.positive?
        Fontist.ui.say("  Failed: #{result[:failed]}")
      end
      Fontist.ui.say("  Duration: #{format_duration(result[:duration])}")
    end

    # Formats duration in human-readable format
    #
    # @param seconds [Float] duration in seconds
    # @return [String] formatted duration
    def format_duration(seconds)
      return "#{seconds.round(2)}s" if seconds < 60

      minutes = (seconds / 60).floor
      remaining_seconds = (seconds % 60).round(2)
      "#{minutes}m #{remaining_seconds}s"
    end

    def detect_latest_catalog
      catalogs = Fontist::Macos::Catalog::CatalogManager.available_catalogs

      if catalogs.empty?
        raise "No macOS font catalogs found. Please specify --plist path/to/catalog.xml"
      end

      catalogs.last # Return the latest version
    end

    def format_bytes(bytes)
      if bytes < 1024
        "#{bytes} B"
      elsif bytes < 1024 * 1024
        "#{(bytes / 1024.0).round(1)} KB"
      else
        "#{(bytes / (1024.0 * 1024)).round(1)} MB"
      end
    end
  end
end
