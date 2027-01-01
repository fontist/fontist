require "thor"
require_relative "cli/class_options"
require_relative "cli/thor_ext"

module Fontist
  class CLI < Thor
    include ClassOptions
    extend ThorExt::Start

    STATUS_SUCCESS = 0
    STATUS_UNKNOWN_ERROR = 1
    STATUS_NON_SUPPORTED_FONT_ERROR = 2
    STATUS_MISSING_FONT_ERROR = 3
    STATUS_LICENSING_ERROR = 4
    STATUS_MANIFEST_COULD_NOT_BE_FOUND_ERROR = 5
    STATUS_MANIFEST_COULD_NOT_BE_READ_ERROR = 6
    STATUS_FONT_INDEX_CORRUPTED = 7
    STATUS_REPO_NOT_FOUND = 8
    STATUS_MAIN_REPO_NOT_FOUND = 9
    STATUS_REPO_COULD_NOT_BE_UPDATED = 10
    STATUS_MANUAL_FONT_ERROR = 11
    STATUS_SIZE_LIMIT_ERROR = 12
    STATUS_FORMULA_NOT_FOUND = 13
    STATUS_FONTCONFIG_NOT_FOUND = 14
    STATUS_FONTCONFIG_FILE_NOT_FOUND = 15
    STATUS_FONTIST_VERSION_ERROR = 17
    STATUS_INVALID_CONFIG_ATTRIBUTE = 16
    STATUS_POLICY_VIOLATION = 18
    STATUS_LOCKFILE_MISMATCH = 19

    ERROR_TO_STATUS = Fontist::RactorSupport.deep_freeze({
      Fontist::Errors::UnsupportedFontError => [STATUS_NON_SUPPORTED_FONT_ERROR],
      Fontist::Errors::MissingFontError => [STATUS_MISSING_FONT_ERROR],
      Fontist::FontOperations::Error => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::CollectionIndexError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::UnsupportedTranscodeError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::SourceNotFoundError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::InstanceError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::SizeLimitError => [
        STATUS_SIZE_LIMIT_ERROR,
        :append,
        "Please specify higher `--size-limit`, or use the `--newest` or " \
        "`--smallest` options.",
      ],
      Fontist::Errors::ManualFontError => [STATUS_MANUAL_FONT_ERROR],
      Fontist::Errors::LicensingError => [STATUS_LICENSING_ERROR],
      Fontist::Errors::LicenseNotAvailableError => [STATUS_FORMULA_NOT_FOUND],
      Fontist::Errors::ManifestCouldNotBeFoundError => [STATUS_MANIFEST_COULD_NOT_BE_FOUND_ERROR,
                                                        :overwrite,
                                                        "Manifest could not be found."],
      Fontist::Errors::ManifestCouldNotBeReadError => [STATUS_MANIFEST_COULD_NOT_BE_READ_ERROR,
                                                       :overwrite,
                                                       "Manifest could not be read."],
      Fontist::Errors::FontIndexCorrupted => [STATUS_FONT_INDEX_CORRUPTED],
      Fontist::Errors::RepoNotFoundError => [STATUS_REPO_NOT_FOUND],
      Fontist::Errors::MainRepoNotFoundError => [STATUS_MAIN_REPO_NOT_FOUND],
      Fontist::Errors::FormulaNotFoundError => [STATUS_FORMULA_NOT_FOUND],
      Fontist::Errors::FontconfigNotFoundError => [STATUS_FONTCONFIG_NOT_FOUND],
      Fontist::Errors::FontconfigFileNotFoundError =>
        [STATUS_FONTCONFIG_FILE_NOT_FOUND],
      Fontist::Errors::FontistVersionError => [STATUS_FONTIST_VERSION_ERROR],
      Fontist::Errors::ComplianceError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::InvalidLockfileError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::InvalidPolicyError => [STATUS_UNKNOWN_ERROR],
      Fontist::Errors::PolicyViolationError => [STATUS_POLICY_VIOLATION],
    })

    def self.exit_on_failure?
      false
    end

    desc "version", "Show fontist version"
    def version
      handle_class_options(options)
      Fontist.ui.say("fontist: #{Fontist::VERSION}")

      # Show formulas repository information if available
      if Dir.exist?(Fontist.formulas_repo_path)
        begin
          require "git"
          repo = Git.open(Fontist.formulas_repo_path)
          repo_url = repo.config["remote.origin.url"] || Fontist.formulas_repo_url
          branch = repo.current_branch
          # Use execute.first for git gem ~> 4.0 compatibility
          log_entry = repo.log(1).execute.first
          revision = log_entry.sha[0..6]
          updated = repo.gcommit(log_entry.sha).date.strftime("%Y-%m-%d")

          Fontist.ui.say("formulas:")
          Fontist.ui.say("  repo: #{repo_url}")
          Fontist.ui.say("  version: #{Fontist.formulas_version}")
          Fontist.ui.say("  branch: #{branch}")
          Fontist.ui.say("  commit: #{revision}")
          Fontist.ui.say("  updated: #{updated}")
        rescue StandardError => e
          Fontist.ui.debug("Could not read formulas repository info: #{e.message}")
        end
      end

      STATUS_SUCCESS
    end

    desc "install FONT...", "Install one or more fonts"
    option :force, type: :boolean, aliases: :f,
                   desc: "Install even if already installed in system"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Install whole formula instead of a font"
    option :accept_all_licenses, type: :boolean,
                                 aliases: ["--confirm-license", :a],
                                 desc: "Accept all license agreements"
    option :hide_licenses, type: :boolean, aliases: :h,
                           desc: "Hide license texts"
    option :no_progress, type: :boolean, aliases: :p,
                         desc: "Hide download progress"
    option :version, type: :string, aliases: :V,
                     desc: "Specify particular version of a font"
    option :smallest, type: :boolean, aliases: :s,
                      desc: "Install the smallest font by file size if several"
    option :newest, type: :boolean, aliases: :n,
                    desc: "Install the newest version of a font if several"
    option :license,
           type: :string,
           desc: "Only formulas matching this license: open, proprietary, " \
                 "or an SPDX identifier (e.g. OFL-1.1, MIT)"
    option :policy,
           type: :string,
           desc: "Enforce a compliance policy file during installation"
    option :choose_formula, type: :boolean,
                            desc: "Choose interactively among matching formulas"
    option :allow_restricted, type: :boolean,
                              desc: "Allow restricted formulas when " \
                                    "unrestricted ones exist"
    option :size_limit,
           type: :numeric, aliases: :S,
           desc: "Specify upper limit for file size of a formula to be installed" \
                 "(default is #{Fontist.formula_size_limit_in_megabytes} MB)"
    option :update_fontconfig, type: :boolean, aliases: :u,
                               desc: "Update fontconfig"
    option :location,
           type: :string, aliases: :l,
           enum: ["fontist", "user", "system"],
           desc: "Install location: fontist (default), user, system"
    # Format selection options
    option :format,
           type: :string,
           desc: "Font format to install (ttf, otf, woff, woff2). " \
                 "If format not available, will convert via Fontisan " \
                 "(fails with an error unless --fallback-to-original)."
    option :fallback_to_original,
           type: :boolean,
           desc: "If conversion fails, install the original format instead"
    option :variable_axes,
           type: :string,
           desc: "Variable axes to match (comma-separated, e.g., 'wght,wdth')"
    option :prefer_variable,
           type: :boolean,
           desc: "Prefer variable fonts over static fonts"
    option :prefer_format,
           type: :string,
           desc: "Preferred format when multiple available"
    option :static, type: :boolean,
                    desc: "Install static fonts instead of variable fonts"
    option :variable, type: :boolean,
                      desc: "Install variable fonts instead of static fonts"
    option :both, type: :boolean,
                  desc: "Install both the static and the variable variants"
    option :transcode_path,
           type: :string,
           desc: "Directory to save transcoded fonts (default: same as install location)"
    option :keep_original,
           type: :boolean,
           default: true,
           desc: "Keep original font after transcoding"
    # Collection options
    option :collection_index,
           type: :numeric,
           desc: "Install only this member of a TTC/OTC collection " \
                 "as a standalone font (0-indexed)"
    # Subsetting options
    option :subset_unicodes,
           type: :string,
           desc: "Keep only these codepoints (e.g., 'U+0020-007E,U+00E9')"
    option :subset_text,
           type: :string,
           desc: "Keep only the glyphs for these characters"
    # Variable-font instancing
    option :instance,
           type: :string,
           desc: "Install a static instance of a variable font " \
                 "(e.g., 'wght=300,wdth=90')"
    def install(*fonts)
      handle_class_options(options)

      if fonts.empty?
        return error("Please specify at least one font to install.",
                     STATUS_UNKNOWN_ERROR)
      end

      selection_error = validate_variant_selection(options)
      return selection_error if selection_error

      # For backward compatibility, use original behavior for single font
      if fonts.size == 1
        confirmation = options[:accept_all_licenses] ? "yes" : "no"
        install_options = options.to_h.transform_keys(&:to_sym)
        install_options[:confirmation] = confirmation
        if options[:location]
          install_options[:location] =
            options[:location]&.to_sym
        end

        Fontist::Font.install(fonts.first, install_options)
        return success
      end

      # Multi-font installation
      confirmation = options[:accept_all_licenses] ? "yes" : "no"
      install_options = options.to_h.transform_keys(&:to_sym)
      install_options[:confirmation] = confirmation
      if options[:location]
        install_options[:location] =
          options[:location]&.to_sym
      end

      result = Fontist::Font.install_many(fonts, install_options)

      # Report results
      if result[:successes].any?
        Fontist.ui.success("Successfully installed #{result[:successes].size} font(s): #{result[:successes].join(', ')}")
      end

      if result[:failures].any?
        Fontist.ui.error("Failed to install #{result[:failures].size} font(s):")
        result[:failures].each do |failure|
          _, mode, message = ERROR_TO_STATUS[failure[:error].class]
          text = if message && mode == :overwrite
                   message
                 elsif message
                   "#{failure[:error].message} #{message}"
                 else
                   failure[:error].message
                 end
          Fontist.ui.error("  - #{failure[:font]}: #{text}")
        end
      end

      # Return appropriate status code
      return STATUS_SUCCESS if result[:failures].empty?

      # If all failed, return the status of the first error
      first_error = result[:failures].first[:error]
      status, = ERROR_TO_STATUS[first_error.class]
      status || STATUS_UNKNOWN_ERROR
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "pack OUTPUT FONT_FILE...",
         "Bundle two or more font files into a TTC/OTC collection"
    def pack(output, *files)
      handle_class_options(options)

      Fontist::FontOperations::Pack.call(output, files)
      Fontist.ui.success("Collection written to #{output}")
      STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "uninstall/remove FONT", "Uninstall font by font or formula"
    def uninstall(font)
      handle_class_options(options)
      fonts_paths = Fontist::Font.uninstall(font)
      Fontist.ui.success("These fonts are removed:")
      Fontist.ui.success(fonts_paths.join("\n"))
      success
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end
    map remove: :uninstall

    desc "status [FONT]", "Show paths of FONT or all fonts"
    def status(font = nil)
      handle_class_options(options)
      paths = Fontist::Font.status(font)
      if paths.empty?
        return error("No font is installed.",
                     STATUS_MISSING_FONT_ERROR)
      end

      success
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "list [FONT]", "List installation status of FONT or fonts in fontist"
    option :license, type: :string,
                     desc: "Only formulas matching this license: open, " \
                           "proprietary, or an SPDX identifier"
    option :details, type: :boolean,
                     desc: "Show license, size and version details per formula"
    def list(font = nil)
      handle_class_options(options)
      formulas = Fontist::Font.list(font)
      if options[:license]
        formulas = formulas.select do |formula, _|
          formula.matches_license?(options[:license])
        end
        return list_license_empty(font) if formulas.empty?
      end
      print_list(formulas, details: options[:details])
      success
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "find", "Find fonts by capabilities"
    option :axes, type: :string,
                  desc: "Variable axes to match (comma-separated, e.g., 'wght,wdth')"
    option :variable, type: :boolean,
                      desc: "Find all variable fonts"
    option :category, type: :string,
                      desc: "Filter by category (sans-serif, serif, monospace, display)"
    option :format, type: :string,
                    desc: "Filter by format (ttf, otf, woff2)"
    option :macos_addons, type: :boolean,
                          desc: "List macOS supplementary (add-on) fonts"
    option :catalog, type: :numeric,
                     desc: "Filter macOS add-on fonts by catalog version " \
                           "(Font7, Font8; e.g. --catalog 8)"
    option :family, type: :string,
                    desc: "Filter results by family name (substring)"
    option :json, type: :boolean,
                  desc: "Output as JSON"
    def find
      handle_class_options(options)

      require_relative "font_finder"
      require_relative "format_spec"

      finder = FontFinder.new(
        format_spec: FormatSpec.new(format: options[:format]),
        category: options[:category],
        catalog: options[:catalog],
        family: options[:family],
      )

      results = if options[:macos_addons] || options[:catalog] ||
          options[:family]
                  finder.macos_addons
                elsif options[:variable]
                  finder.variable_fonts
                elsif options[:axes]
                  axes = options[:axes].split(",").map(&:strip)
                  finder.by_axes(axes)
                elsif options[:category]
                  finder.by_category(options[:category])
                elsif options[:format]
                  finder.by_format(options[:format])
                else
                  error("Please specify --axes, --variable, --category, " \
                        "--format, or --macos-addons", STATUS_UNKNOWN_ERROR)
                  return
                end

      if options[:json]
        Fontist.ui.say(Fontist::JSON.pretty(results.map(&:to_h)))
      else
        print_find_results(results)
      end

      success
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "relationships FONT", "Show declared font relationships"
    long_desc <<-LONGDESC
      Shows the relationships declared for FONT by the formulas (families it
      substitutes for, metric-compatible families, style-of) and the fonts
      that declare they can substitute for FONT.
    LONGDESC
    option :json, type: :boolean, desc: "Output as JSON"
    def relationships(font)
      handle_class_options(options)
      declared = Fontist::Relationships.declared(font)
      providers = Fontist::Relationships.substitutes(font)
      if options[:json]
        Fontist.ui.say(
          Fontist::JSON.pretty(relationships_payload(font, declared, providers)),
        )
      else
        print_relationships(font, declared, providers)
      end
      success
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "css FAMILY", "Print a Google Fonts CSS URL, or build local CSS"
    long_desc <<-LONGDESC
      Prints the Google Fonts CSS2 URL for FAMILY (no network, no install).
      With --local, copies or converts installed font files into --output-dir
      and writes fonts.css there. --unicode-ranges splits each face into
      Unicode block subsets with unicode-range descriptors; --font-format
      accepts a comma-separated list of formats.
    LONGDESC
    option :styles, type: :string,
                    desc: "Comma-separated weights, 'i' for italic " \
                          "(e.g., 300,300i,600,600i)"
    option :display, type: :string, default: "swap",
                     desc: "font-display: auto, block, swap, fallback, optional"
    option :format, type: :string, default: "url",
                    desc: "Output: url or link (HTML <link> tag)"
    option :local, type: :boolean, desc: "Build CSS from installed fonts"
    option :output_dir, type: :string, desc: "Directory for --local output"
    option :url_prefix, type: :string,
                        desc: "URL prefix of font files in --local fonts.css"
    option :font_format, type: :string,
                         desc: "Font format(s) for --local, comma-separated " \
                               "(woff2, woff, ttf, otf)"
    option :unicode_ranges, type: :boolean,
                            desc: "Split each face into Unicode block " \
                                  "subsets with unicode-range descriptors"
    option :unicode_range, type: :string, repeatable: true,
                           desc: "Unicode ranges for one subset block " \
                                 "(repeatable, e.g. 'U+0000-00FF')"
    def css(family)
      handle_class_options(options)
      return css_local(family) if options[:local]

      css_google(family)
    rescue Fontist::Css::UnknownFamilyError
      css_error($!, STATUS_NON_SUPPORTED_FONT_ERROR)
    rescue Fontist::Errors::MissingFontError
      css_error($!, STATUS_MISSING_FONT_ERROR)
    rescue Fontist::Errors::GeneralError
      css_error($!, STATUS_UNKNOWN_ERROR)
    end

    desc "update", "Update formulas"
    def update
      handle_class_options(options)
      Formula.update_formulas_repo
      Fontist.ui.success("Formulas have been successfully updated.")
      success
    rescue Fontist::Errors::RepoCouldNotBeUpdatedError => e
      Fontist.ui.error(e.message)
      STATUS_REPO_COULD_NOT_BE_UPDATED
    end

    desc "migrate-formulas INPUT [OUTPUT]",
         "Migrate v4 formulas to v5 schema"
    option :verbose, type: :boolean, desc: "Show detailed progress"
    option :dry_run, type: :boolean,
                     desc: "Show what would be done without making changes"
    def migrate_formulas(input, output = nil)
      handle_class_options(options)

      require_relative "import/v4_to_v5_migrator"

      migrator = Fontist::Import::V4ToV5Migrator.new(input, output,
                                                     verbose: options[:verbose],
                                                     dry_run: options[:dry_run])

      results = migrator.migrate_all

      if results[:failed].positive?
        Fontist.ui.error("Migration completed with #{results[:failed]} error(s)")
        STATUS_UNKNOWN_ERROR
      else
        Fontist.ui.success("Migrated #{results[:migrated]} formula(s), " \
                           "skipped #{results[:skipped]} already v5 formula(s)")
        success
      end
    rescue Fontist::Errors::GeneralError => e
      handle_error(e)
    end

    desc "manifest SUBCOMMAND ...ARGS", "Manage font manifests"
    subcommand "manifest", Fontist::ManifestCLI

    desc "create-formula URL", "Create a new formula with fonts from URL"
    option :name, desc: "Example: Times New Roman"
    option :mirror, repeatable: true
    option :subdir, desc: "Subdirectory to take fonts from, starting with the " \
                          "root dir, e.g.: stixfonts-2.10/fonts/static_otf. May include `fnmatch` patterns."
    option :file_pattern, desc: "File pattern, e.g. '*.otf'. " \
                                "Uses `fnmatch` patterns."
    option :name_prefix, desc: "Prefix to add to all font family names, " \
                               "e.g. 'Wine ' for compatibility fonts"
    option :header, repeatable: true,
                    desc: "HTTP header for the URL, as 'Name: Value' " \
                          "(repeatable, e.g. 'Authorization: token ...')"
    option :schema_version, type: :numeric, default: 5,
                            desc: "Formula schema version (default: 5; 6 adds style metadata)"
    def create_formula(url)
      handle_class_options(options)
      name = Fontist::Import::CreateFormula.new(url, options).call
      Fontist.ui.say("#{name} formula has been successfully created")
      success
    end

    desc "rebuild-index", "Rebuild formula index (used by formulas maintainers)"
    long_desc <<-LONGDESC
      Index should be rebuilt when any formula changes.

      It is done automatically when formulas are updated, or private formulas
      are set up.
    LONGDESC
    def rebuild_index
      handle_class_options(options)
      Fontist::Index.rebuild
      Fontist.ui.say("Formula index has been rebuilt.")
      STATUS_SUCCESS
    end

    desc "macos-catalogs", "List available macOS font catalogs"
    def macos_catalogs
      handle_class_options(options)

      catalogs = Fontist::Macos::Catalog::CatalogManager.available_catalogs

      if catalogs.empty?
        Fontist.ui.error("No macOS font catalogs found.")
        Fontist.ui.say("Expected location: /System/Library/AssetsV2/")
        Fontist.ui.say("\nYou can specify a catalog manually with:")
        Fontist.ui.say("  fontist import macos --plist path/to/com_apple_MobileAsset_FontX.xml")
        return STATUS_UNKNOWN_ERROR
      end

      Fontist.ui.say("Available macOS Font Catalogs:")
      catalogs.each do |catalog_path|
        version = Fontist::Macos::Catalog::CatalogManager.detect_version(catalog_path)
        size = File.size(catalog_path)
        size_str = format_bytes(size)

        Fontist.ui.say("  Font#{version}: #{catalog_path} (#{size_str})")
      end

      Fontist.ui.say("\nTo import a catalog:")
      Fontist.ui.say("  fontist import macos --plist <path>")

      STATUS_SUCCESS
    end

    desc "repo SUBCOMMAND ...ARGS", "Manage custom repositories"
    subcommand "repo", Fontist::RepoCLI

    desc "import SUBCOMMAND ...ARGS", "Manage imports"
    subcommand "import", Fontist::ImportCLI

    desc "fontconfig SUBCOMMAND ...ARGS", "Manage fontconfig"
    subcommand "fontconfig", Fontist::FontconfigCLI

    desc "config SUBCOMMAND ...ARGS", "Manage fontist config"
    subcommand "config", Fontist::ConfigCLI

    desc "convert SUBCOMMAND ...ARGS",
         "Convert, extract, instance or subset a font file"
    subcommand "convert", Fontist::ConvertCLI

    desc "mcp SUBCOMMAND ...ARGS", "MCP agent server and tool client"
    subcommand "mcp", Fontist::McpCLI

    desc "cache SUBCOMMAND ...ARGS", "Manage fontist cache"
    subcommand "cache", Fontist::CacheCLI

    desc "index SUBCOMMAND ...ARGS", "Manage system font index"
    subcommand "index", Fontist::IndexCLI

    desc "archive SUBCOMMAND ...ARGS",
         "Pack fonts into a redistributable archive, or install one"
    subcommand "archive", Fontist::ArchiveCLI

    desc "lock SUBCOMMAND ...ARGS", "Write or verify a font lockfile"
    subcommand "lock", Fontist::LockCLI

    desc "sbom SUBCOMMAND ...ARGS", "Export a CycloneDX or SPDX SBOM"
    subcommand "sbom", Fontist::SbomCLI

    desc "policy SUBCOMMAND ...ARGS",
         "Check compliance policies and generate attribution notices"
    subcommand "policy", Fontist::PolicyCLI

    desc "foundry SUBCOMMAND ...ARGS",
         "Build, verify, publish and audit foundry font packages"
    subcommand "foundry", Fontist::FoundryCLI

    desc "provenance SUBCOMMAND ...ARGS",
         "Generate and verify build provenance metadata"
    subcommand "provenance", Fontist::ProvenanceCLI

    private

    def success
      STATUS_SUCCESS
    end

    def css_google(family)
      kind = options[:format]
      unless %w[url link].include?(kind)
        raise Fontist::Css::InvalidOptionError,
              "Invalid format '#{kind}'. Use url or link."
      end

      $stdout.puts Fontist::Css.public_send(
        kind, family, styles: options[:styles], display: options[:display]
      )
      success
    end

    # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
    def css_local(family)
      unless options[:output_dir]
        raise Fontist::Css::InvalidOptionError, "--local requires --output-dir."
      end

      ranges = options[:unicode_range]
      if (ranges.nil? || ranges.empty?) && options[:unicode_ranges]
        ranges = true
      end
      path = Fontist::Css.local(
        family, output_dir: options[:output_dir],
        url_prefix: options[:url_prefix], styles: options[:styles],
        font_format: options[:font_format], unicode_ranges: ranges
      )
      $stdout.puts path
      success
    end

    # Errors go to stderr so stdout carries only the result.
    def css_error(exception, status)
      warn exception.message
      status
    end

    def handle_error(exception)
      status, mode, message = ERROR_TO_STATUS[exception.class]
      raise exception unless status

      text = if message && mode == :overwrite
               message
             elsif message
               "#{exception.message} #{message}"
             else
               exception.message
             end

      error(text, status)
    end

    def error(message, status)
      Fontist.ui.error(message)
      status
    end

    def validate_variant_selection(options)
      if options[:static] && options[:instance]
        error("--static cannot be combined with --instance: " \
              "instancing already produces a static font from a " \
              "variable font.", STATUS_UNKNOWN_ERROR)
      elsif options[:both] && (options[:static] || options[:variable])
        error("--both cannot be combined with --static or --variable: " \
              "--both already installs both variants.", STATUS_UNKNOWN_ERROR)
      end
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

    def print_yaml(object)
      Fontist.ui.say(YAML.dump(object))
    end

    # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
    def print_list(formulas, details: false)
      formulas.each do |formula, fonts|
        Fontist.ui.say(formula.key)
        print_formula_details(formula) if details

        fonts.each do |font, styles|
          Fontist.ui.say(" #{font.name}")

          styles.each do |style, installed|
            opts = []
            opts << "manual" if formula.manual?
            opts << "embedding: #{style.embedding.join(', ')}" if style.embedding&.any?
            opts << install_label(installed)
            msg = "  #{style.type} (#{opts.join(', ')})"

            if installed
              Fontist.ui.success(msg)
            else
              Fontist.ui.error(msg)
            end
          end
        end
      end
    end
    # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

    def list_license_empty(font)
      subject = font ? "for '#{font}' " : ""
      error("No formulas #{subject}match license '#{options[:license]}'.",
            STATUS_FORMULA_NOT_FOUND)
    end

    def print_formula_details(formula)
      Fontist.ui.say("  License: #{formula.license_label}")
      if formula.restricted?
        Fontist.ui.say("  Restrictions: #{formula.restriction_label}")
      end
      versions = formula.all_fonts.flat_map(&:styles)
        .filter_map(&:version).uniq
      Fontist.ui.say("  Version: #{versions.join(', ')}") if versions.any?
      size = formula.file_size
      Fontist.ui.say("  Size: #{format_bytes(size)}") if size
    end

    def install_label(status)
      case status
      when true then "installed"
      when false then "not installed"
      else "installed (system)"
      end
    end

    def relationships_payload(font, declared, providers)
      {
        font: font,
        substitutes_for: Array(declared.substitutes_for),
        compatible_with: Array(declared.compatible_with),
        style_of: declared.style_of,
        substitutes: providers.map do |match|
          { family: match.family, formula: match.formula,
            license: match.license_label }
        end,
      }
    end

    def print_relationships(font, declared, providers)
      Fontist.ui.say("Relationships for '#{font}':")
      if declared.empty? && providers.empty?
        Fontist.ui.say("  (none declared)")
        return
      end

      if Array(declared.substitutes_for).any?
        Fontist.ui.say("  Substitutes for: " \
                       "#{declared.substitutes_for.join(', ')}")
      end
      if Array(declared.compatible_with).any?
        Fontist.ui.say("  Compatible with: " \
                       "#{declared.compatible_with.join(', ')}")
      end
      Fontist.ui.say("  Style of: #{declared.style_of}") if declared.style_of
      return if providers.empty?

      Fontist.ui.say("  Fonts that can substitute for '#{font}':")
      providers.each do |match|
        Fontist.ui.say("    #{match.family} [#{match.formula}; " \
                       "#{match.license_label}]")
      end
    end

    def print_find_results(results)
      if results.empty?
        Fontist.ui.say("No fonts found matching criteria")
        return
      end

      Fontist.ui.say("Found #{results.count} fonts:\n")

      results.each do |match|
        Fontist.ui.say("  #{match.name}")
        Fontist.ui.say("    Axes: #{match.axes.join(', ')}") if match.axes&.any?
        Fontist.ui.say("    Format: #{match.format}") if match.format
        Fontist.ui.say("    Category: #{match.category}") if match.category
        Fontist.ui.say("    Formula: #{match.formula}") if match.formula
        if match.catalog
          Fontist.ui.say(
            "    Catalog: #{Fontist::MacosFrameworkMetadata.description(match.catalog)}",
          )
        end
        print_find_metadata(match.metadata) if match.metadata
      end
    end

    def print_find_metadata(metadata)
      metadata.styles.each do |style|
        parts = []
        if style.unicode
          parts << "unicode #{style.unicode.total_codepoints} codepoints " \
                   "(#{Array(style.unicode.ranges).size} ranges)"
        end
        if style.opentype_features&.any?
          parts << "features #{style.opentype_features.join(', ')}"
        end
        if style.color_formats&.any?
          parts << "color #{style.color_formats.join(', ')}"
        end
        unless style.fs_type.nil?
          parts << "fsType #{style.fs_type}"
        end
        next if parts.empty?

        Fontist.ui.say("    Metadata (#{style.type}): #{parts.join('; ')}")
      end
    end
  end
end
