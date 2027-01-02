require "down"
require "digest"
require "singleton"
require "pathname"
# The umbrella gem ships Lutaml::Model and is required by name so the
# activation is deterministic: lutaml-model (pulled transitively, e.g. by
# fontisan) also provides lutaml/model paths, and the umbrella's entry
# loads its own engine through relative requires before either could win
# a bare require. Later `require "lutaml/model"` calls become no-ops.
require "lutaml"

require_relative "fontist/errors"
require_relative "fontist/version"
require_relative "fontist/ractor_support"
require_relative "fontist/context"
require_relative "fontist/global"
require_relative "fontist/cache"
require_relative "fontist/from_file_cache"
require_relative "fontist/memoizable"
require_relative "fontist/path_scanning"
require_relative "fontist/utils"
require_relative "fontist/yaml"
require_relative "fontist/yaml_backend"

module Fontist
  # Core classes
  autoload :Archive, "#{__dir__}/fontist/archive"
  autoload :ArchiveCLI, "#{__dir__}/fontist/archive_cli"
  autoload :Config, "#{__dir__}/fontist/config"
  autoload :Css, "#{__dir__}/fontist/css"
  autoload :Mcp, "#{__dir__}/fontist/mcp"
  autoload :Embedding, "#{__dir__}/fontist/embedding"
  autoload :JSON, "#{__dir__}/fontist/json"
  autoload :Font, "#{__dir__}/fontist/font"
  autoload :FontCollection, "#{__dir__}/fontist/font_collection"
  autoload :FontFile, "#{__dir__}/fontist/font_file"
  autoload :FontFinder, "#{__dir__}/fontist/font_finder"
  autoload :FontMatch, "#{__dir__}/fontist/font_finder"
  autoload :FontInstaller, "#{__dir__}/fontist/font_installer"
  autoload :FontModel, "#{__dir__}/fontist/font_model"
  autoload :FontPath, "#{__dir__}/fontist/font_path"
  autoload :FontRelationships, "#{__dir__}/fontist/font_relationships"
  autoload :FontStyle, "#{__dir__}/fontist/font_style"
  autoload :Fontconfig, "#{__dir__}/fontist/fontconfig"
  autoload :FontOperations, "#{__dir__}/fontist/font_operations"
  autoload :Weights, "#{__dir__}/fontist/weights"
  autoload :FormatSpec, "#{__dir__}/fontist/format_spec"
  autoload :Formula, "#{__dir__}/fontist/formula"
  autoload :FormulaCollection, "#{__dir__}/fontist/formula"
  autoload :FormulaMetadata, "#{__dir__}/fontist/formula_metadata"
  autoload :FormulaMetadataStyle, "#{__dir__}/fontist/formula_metadata"
  autoload :UnicodeCoverage, "#{__dir__}/fontist/formula_metadata"
  autoload :VariationAxis, "#{__dir__}/fontist/formula_metadata"
  autoload :NamedInstance, "#{__dir__}/fontist/formula_metadata"
  autoload :Foundry, "#{__dir__}/fontist/foundry"
  autoload :Provenance, "#{__dir__}/fontist/provenance"
  autoload :FormulaChoice, "#{__dir__}/fontist/formula_choice"
  autoload :FormulaPicker, "#{__dir__}/fontist/formula_picker"
  autoload :FormulaSuggestion, "#{__dir__}/fontist/formula_suggestion"
  autoload :Helpers, "#{__dir__}/fontist/helpers"
  autoload :Relationships, "#{__dir__}/fontist/relationships"
  autoload :Restrictions, "#{__dir__}/fontist/restrictions"
  autoload :Import, "#{__dir__}/fontist/import"
  autoload :ImportSource, "#{__dir__}/fontist/import_source"
  autoload :InstallLocation, "#{__dir__}/fontist/install_location"
  autoload :Licenses, "#{__dir__}/fontist/licenses"
  autoload :Lockfile, "#{__dir__}/fontist/lockfile"
  autoload :LockfileFormula, "#{__dir__}/fontist/lockfile"
  autoload :LockfileFont, "#{__dir__}/fontist/lockfile"
  autoload :LockfileIssue, "#{__dir__}/fontist/lockfile"
  autoload :LockfileResource, "#{__dir__}/fontist/lockfile"
  autoload :LockfileStyle, "#{__dir__}/fontist/lockfile"
  autoload :LockfileVerification, "#{__dir__}/fontist/lockfile"
  autoload :Notice, "#{__dir__}/fontist/notice"
  autoload :Policy, "#{__dir__}/fontist/policy"
  autoload :PolicyRule, "#{__dir__}/fontist/policy"
  autoload :Sbom, "#{__dir__}/fontist/sbom"
  autoload :StyleVersion, "#{__dir__}/fontist/style_version"
  autoload :Update, "#{__dir__}/fontist/update"

  # Index classes
  autoload :Index, "#{__dir__}/fontist/index"
  autoload :IndexEntry, "#{__dir__}/fontist/index"
  autoload :IndexStats, "#{__dir__}/fontist/system_index"
  autoload :SystemIndexFont, "#{__dir__}/fontist/system_index"
  autoload :SystemIndexFontCollection, "#{__dir__}/fontist/system_index"
  autoload :SystemIndex, "#{__dir__}/fontist/system_index"

  # Data models
  autoload :CollectionFile, "#{__dir__}/fontist/collection_file"
  autoload :ScanRowFonts, "#{__dir__}/fontist/scan_row_fonts"
  autoload :DeclaredWeights, "#{__dir__}/fontist/declared_weights"
  autoload :WeightCut, "#{__dir__}/fontist/kernel_types"
  autoload :ManifestCut, "#{__dir__}/fontist/kernel_types"
  autoload :PlanStyle, "#{__dir__}/fontist/kernel_types"
  autoload :InstancingRequest, "#{__dir__}/fontist/kernel_types"
  autoload :InstallPlan, "#{__dir__}/fontist/kernel_types"
  autoload :KernelSurface, "#{__dir__}/fontist/kernel_surface"
  autoload :Discovery, "#{__dir__}/fontist/discovery"
  autoload :ScopedPolicy, "#{__dir__}/fontist/scoped_policy"
  autoload :ScopedFonts, "#{__dir__}/fontist/scoped_fonts"
  autoload :FaceResolution, "#{__dir__}/fontist/kernel_types"
  autoload :SubstituteFamily, "#{__dir__}/fontist/kernel_types"
  autoload :FamilyInfo, "#{__dir__}/fontist/kernel_types"
  autoload :FaceAxis, "#{__dir__}/fontist/kernel_types"
  autoload :FileStamp, "#{__dir__}/fontist/kernel_types"
  autoload :CatalogFile, "#{__dir__}/fontist/kernel_types"
  autoload :FontReload, "#{__dir__}/fontist/kernel_types"
  autoload :CatalogSnapshot, "#{__dir__}/fontist/kernel_types"
  autoload :PlatformListing, "#{__dir__}/fontist/kernel_types"
  autoload :Engine, "#{__dir__}/fontist/engine"
  autoload :Ffi, "#{__dir__}/fontist/ffi"
  autoload :RubyTier, "#{__dir__}/fontist/ruby_tier"
  autoload :Extract, "#{__dir__}/fontist/extract"
  autoload :ExtractOptions, "#{__dir__}/fontist/extract"
  autoload :Resource, "#{__dir__}/fontist/resource"
  autoload :ResourceCollection, "#{__dir__}/fontist/resource_collection"

  # Font sources
  autoload :GoogleImportSource, "#{__dir__}/fontist/google_import_source"
  autoload :MacosImportSource, "#{__dir__}/fontist/macos_import_source"
  autoload :SilImportSource, "#{__dir__}/fontist/sil_import_source"
  autoload :MacosFrameworkMetadata,
           "#{__dir__}/fontist/macos_framework_metadata"
  autoload :WindowsImportSource, "#{__dir__}/fontist/windows_import_source"
  autoload :WindowsFodMetadata, "#{__dir__}/fontist/windows_fod_metadata"

  # Manifest classes
  autoload :Manifest, "#{__dir__}/fontist/manifest"
  autoload :ManifestFont, "#{__dir__}/fontist/manifest"
  autoload :ManifestRequest, "#{__dir__}/fontist/manifest_request"
  autoload :ManifestRequestFont, "#{__dir__}/fontist/manifest_request"
  autoload :ManifestResponse, "#{__dir__}/fontist/manifest_response"
  autoload :ManifestResponseFont, "#{__dir__}/fontist/manifest_response"
  autoload :ManifestResponseFontStyle, "#{__dir__}/fontist/manifest_response"

  # System
  autoload :Info, "#{__dir__}/fontist/repo"
  autoload :Repo, "#{__dir__}/fontist/repo"
  autoload :SystemFont, "#{__dir__}/fontist/system_font"

  # CLI
  autoload :CLI, "#{__dir__}/fontist/cli"
  autoload :CacheCLI, "#{__dir__}/fontist/cache_cli"
  autoload :ConfigCLI, "#{__dir__}/fontist/config_cli"
  autoload :ConvertCLI, "#{__dir__}/fontist/convert_cli"
  autoload :FontconfigCLI, "#{__dir__}/fontist/fontconfig_cli"
  autoload :FoundryCLI, "#{__dir__}/fontist/foundry_cli"
  autoload :ImportCLI, "#{__dir__}/fontist/import_cli"
  autoload :IndexCLI, "#{__dir__}/fontist/index_cli"
  autoload :LockCLI, "#{__dir__}/fontist/lock_cli"
  autoload :ManifestCLI, "#{__dir__}/fontist/manifest_cli"
  autoload :McpCLI, "#{__dir__}/fontist/mcp_cli"
  autoload :PolicyCLI, "#{__dir__}/fontist/policy_cli"
  autoload :ProvenanceCLI, "#{__dir__}/fontist/provenance_cli"
  autoload :RepoCLI, "#{__dir__}/fontist/repo_cli"
  autoload :SbomCLI, "#{__dir__}/fontist/sbom_cli"
  autoload :ThorExt, "#{__dir__}/fontist/cli/thor_ext"
  autoload :ValidationReport, "#{__dir__}/fontist/validation"
  autoload :ValidationCache, "#{__dir__}/fontist/validation"
  autoload :FontValidationResult, "#{__dir__}/fontist/validation"
  autoload :Validator, "#{__dir__}/fontist/validator"
  autoload :ValidateCLI, "#{__dir__}/fontist/validate_cli"

  # Namespace modules
  autoload :Indexes, "#{__dir__}/fontist/indexes"
  autoload :InstallLocations, "#{__dir__}/fontist/install_locations"
  autoload :Resources, "#{__dir__}/fontist/resources"
  autoload :Macos, "#{__dir__}/fontist/macos"
  # The Rust tier probe (ext/fontist_native): loaded eagerly (it is
  # tiny) so Fontist::Native.available? exists before any consumer
  # touches it, whatever order the extension loads in.
  require_relative "fontist/native"

  def self.ui
    Fontist::Utils::UI
  end

  # The context of the current Ractor (fontist/fontist#643): the global
  # read-only content published by the boot phase (Fontist::Global), plus the
  # per-Ractor context information.
  def self.context
    Fontist::Context.current
  end

  # Run the block with +context+ as the current context. Two explicit
  # contexts in one Ractor keep separate memos and settings.
  def self.with_context(context, &block)
    return yield if context.nil?

    Fontist::Context.with(context, &block)
  end

  # The global read-only content published by the boot phase
  # (Fontist::Global), or nil before it ran.
  def self.global
    Fontist::Global.published
  end

  def self.lib_path
    Fontist.root_path.join("lib")
  end

  def self.root_path
    Pathname.new(File.dirname(__dir__))
  end

  def self.fontist_path
    Pathname.new(ENV["FONTIST_PATH"] || default_fontist_path)
  end

  def self.default_fontist_path
    Pathname.new(File.join(Dir.home, ".fontist"))
  end

  def self.fonts_path
    Pathname.new(config[:fonts_path])
  end

  def self.formulas_repo_path
    Fontist.fontist_version_path.join("formulas")
  end

  def self.fontist_version_path
    Fontist.fontist_path.join("versions", formulas_version)
  end

  def self.formulas_version
    "v5"
  end

  def self.formulas_repo_url
    "https://github.com/fontist/formulas.git"
  end

  def self.formulas_path
    path = Context.current.setting(:formulas_path)
    return path if path.is_a?(Pathname)
    return Pathname.new(path) if path

    Fontist.formulas_repo_path.join("Formulas")
  end

  def self.formulas_path=(path)
    Context.current.set_setting(:formulas_path, path && Pathname.new(path))
  end

  def self.private_formulas_path
    Fontist.formulas_path.join("private")
  end

  def self.downloads_path
    Fontist.fontist_path.join("downloads")
  end

  def self.import_cache_path=(path)
    Context.current.set_setting(:import_cache_path, Pathname.new(path)) if path
  end

  def self.import_cache_path
    path = Context.current.setting(:import_cache_path)
    path = Pathname.new(path) if path.is_a?(String)
    return path if path

    env = ENV.fetch("FONTIST_IMPORT_CACHE", nil)
    env ? Pathname.new(env) : Fontist.fontist_path.join("import_cache")
  end

  def self.system_file_path
    Fontist.lib_path.join("fontist", "system.yml")
  end

  def self.excluded_fonts_path
    Fontist.lib_path.join("fontist", "exclude.yml")
  end

  def self.system_index_path
    Fontist.fontist_path.join("system_index.default_family.yml")
  end

  def self.system_preferred_family_index_path
    Fontist.fontist_path.join("system_index.preferred_family.yml")
  end

  def self.fontist_index_path
    Fontist.fontist_path.join("fontist_index.default_family.yml")
  end

  def self.fontist_preferred_family_index_path
    Fontist.fontist_path.join("fontist_index.preferred_family.yml")
  end

  def self.user_index_path
    Fontist.fontist_path.join("user_index.default_family.yml")
  end

  def self.user_preferred_family_index_path
    Fontist.fontist_path.join("user_index.preferred_family.yml")
  end

  def self.formula_index_path
    formula_index_dir.join("formula_index.default_family.yml")
  end

  def self.formula_preferred_family_index_path
    formula_index_dir.join("formula_index.preferred_family.yml")
  end

  def self.formula_filename_index_path
    formula_index_dir.join("filename_index.yml")
  end

  def self.formula_index_dir
    Fontist.fontist_version_path
  end

  def self.formula_size_limit_in_megabytes
    ENV.fetch("FONTIST_FORMULA_SIZE_LIMIT", 300).to_i
  end

  def self.preferred_family?
    !!Context.current.setting(:preferred_family, false)
  end

  def self.preferred_family=(bool)
    Context.current.set_setting(:preferred_family, bool)
  end

  def self.open_timeout
    config[:open_timeout]
  end

  def self.read_timeout
    config[:read_timeout]
  end

  def self.config
    Fontist::Config.instance.values
  end

  def self.config_path
    Fontist.fontist_path.join("config.yml")
  end

  def self.use_cache?
    Context.current.setting(:use_cache, true)
  end

  def self.use_cache=(bool)
    Context.current.set_setting(:use_cache, bool)
  end

  # Whether the platform's font service (CoreText on macOS, DirectWrite/GDI/
  # registry on Windows) is an opt-in discovery source (fontist#711). Off by
  # default: folder discovery is unchanged. `FONTIST_PLATFORM_FONTS=1` opts
  # in for a process; an explicit `Fontist.platform_fonts = true` (or false)
  # wins. The platform source needs a Rust-backed tier built with that
  # platform's feature (released macOS and Windows gems include it).
  def self.platform_fonts?
    Context.current.setting(:platform_fonts) do
      ENV.fetch("FONTIST_PLATFORM_FONTS", "").match?(/\A(?:1|true|yes|on)\z/i)
    end
  end

  def self.platform_fonts=(bool)
    value = bool == true
    Context.current.set_setting(:platform_fonts, value)
    Fontist::SystemFont.reset_font_paths_cache unless Context.current.read_only?
    value
  end

  def self.log_level=(level)
    Fontist.ui.level = level
  end

  def self.interactive?
    !!Context.current.setting(:interactive, false)
  end

  def self.interactive=(bool)
    Context.current.set_setting(:interactive, bool)
  end

  def self.auto_overwrite
    Context.current.setting(:auto_overwrite)
  end

  def self.auto_overwrite=(value)
    Context.current.set_setting(:auto_overwrite, value)
  end

  def self.google_fonts_key
    ENV["GOOGLE_FONTS_API_KEY"] || config[:google_fonts_key]
  end

  def self.formulas_repo_path_exists!
    return true if Dir.exist?(Fontist.formulas_repo_path.join("Formulas"))

    # A worker Ractor never updates the formulas repo (a git clone is a
    # process-wide side effect); the boot phase owns it.
    return false if RactorSupport.non_main_ractor?

    # Auto-update formulas repo if it doesn't exist (lazy initialization).
    # This ensures formulas are always discoverable without requiring
    # explicit `fontist update`.
    Formula.update_formulas_repo

    true
  end

  # Boot phase of the Ractor split (fontist/fontist#643). Main Ractor only.
  #
  # Optionally installs +manifest+ first (a Hash or the path to a YAML
  # manifest), then publishes the global read-only content compile-time
  # lookups need — the installed-font indexes, the system and fontist font
  # paths, and the module settings — as a frozen, shareable {Global}. Worker
  # Ractors read that content and never touch main-Ractor state. Idempotent:
  # every call replaces the content with one built from the current state.
  #
  # @param manifest [Hash, String, nil] a manifest to install before publishing
  # @param options [Hash] options forwarded to Manifest#install
  # @return [Global] the published global read-only content
  # @raise [Errors::GeneralError] when called outside the main Ractor
  #
  # @example Install, then let worker Ractors resolve fonts
  #   Fontist.publish_ractor_state!({ "Arial" => nil })
  #   Ractor.new do
  #     Fontist::Manifest.from_hash({ "Arial" => nil }, locations: true).to_hash
  #   end.value
  def self.publish_ractor_state!(manifest = nil, **options)
    install_ractor_state_manifest!(manifest, options) if manifest

    # Everything a worker needs must exist in the main Ractor first: the
    # worker-path classes, the third-party shims, the Lutaml mapping
    # snapshots and the formula lookup sidecars a worker only reads.
    load_ractor_worker_path!
    RactorSupport.apply_third_party_shims!
    RactorSupport.publish_lutaml_mappings!
    RactorSupport.prepare_formula_lookups!
    RactorSupport.prepare_lutaml_state_defaults!

    Global.publish!(ractor_state)
  end

  # Load every class a worker Ractor's compile-time lookup path autoloads, so
  # their Lutaml mapping snapshots publish from the main Ractor (a class
  # first loaded inside a worker cannot publish one). Resolved here, not in
  # a constant, so the autoloads stay lazy at boot.
  def self.load_ractor_worker_path!
    (worker_path_indexes + worker_path_models).each(&:name)
  end

  def self.worker_path_indexes
    [Config, SystemFont, SystemIndex, Indexes::FontistIndex, Indexes::UserIndex,
     Indexes::SystemIndex, Indexes::SnapshotCollection, Global]
  end
  private_class_method :worker_path_indexes

  def self.worker_path_models
    [Manifest, ManifestRequest, ManifestResponse, Formula, Font, Weights,
     DeclaredWeights, FormatSpec, FormatMatcher, Engine, RubyTier,
     KernelSurface, WeightCut, ManifestCut, PlanStyle, InstancingRequest,
     InstallPlan]
  end
  private_class_method :worker_path_models
  private_class_method :load_ractor_worker_path!

  # rubocop:disable-next Metrics/MethodLength
  def self.install_ractor_state_manifest!(manifest, options)
    model = if manifest.is_a?(String)
              Manifest.model_from_file(manifest)
            else
              Manifest.from_hash(manifest)
            end
    model.install(**options)

    # The installs changed the font directories: drop the main-Ractor scans
    # so the state is built from what is on disk now.
    SystemFont.reset_font_paths_cache
    Indexes::FontistIndex.reset_cache
    Indexes::UserIndex.reset_cache
    Indexes::SystemIndex.reset_cache
  end
  private_class_method :install_ractor_state_manifest!

  # The global read-only content of the boot phase (Fontist::Global).
  #
  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  # (a data declaration: every member is one line by design)
  def self.ractor_state
    indexes = {
      fontist: Indexes::FontistIndex.instance,
      user: Indexes::UserIndex.instance,
      system: Indexes::SystemIndex.instance,
    }

    Global.new(
      settings: {
        formulas_path: formulas_path.to_s,
        import_cache_path: import_cache_path.to_s,
        preferred_family: preferred_family?,
        use_cache: use_cache?,
        platform_fonts: platform_fonts?,
        interactive: interactive?,
        auto_overwrite: auto_overwrite,
        ui_level: ui.level,
        user_os: Utils::System.user_os.to_s,
      },
      system_font_paths: SystemFont.system_font_paths,
      fontist_font_paths: SystemFont.fontist_font_paths,
      indexes: indexes.transform_values do |index|
        index.fonts.map { |font| ractor_index_entry(font) }
      end,
    )
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength
  private_class_method :ractor_state

  # One index entry as plain data — strings, integers, booleans and arrays
  # only — so the state can be made shareable.
  # rubocop:disable-next Metrics/MethodLength
  def self.ractor_index_entry(font)
    {
      path: font.path,
      full_name: font.full_name,
      family_name: font.family_name,
      type: font.type,
      preferred_family_name: font.preferred_family_name,
      preferred_subfamily_name: font.preferred_subfamily_name,
      collection_index: font.collection_index,
      variable_font: !!font.variable_font,
      variable_axes: Array(font.variable_axes),
      format: font.format,
    }
  end
  private_class_method :ractor_index_entry
end

Fontist::YamlBackend.activate!
