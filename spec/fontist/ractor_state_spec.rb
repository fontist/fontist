# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

# The boot/worker Ractor split (fontist/fontist#643). The boot phase —
# `Fontist.publish_ractor_state!`, main Ractor only — publishes a frozen,
# shareable snapshot of the installed-font state; worker Ractors answer
# compile-time lookups (the locate leg of a metanorma compile) from it,
# without writing class state, spawning threads or changing directory.
RSpec.describe "Ractor state" do
  before do
    unless defined?(Ractor) && Ractor.respond_to?(:main)
      skip "Ractor is not available on this Ruby"
    end
  end

  around do |example|
    Dir.mktmpdir("fontist-ractor") do |dir|
      @dir = dir
      previous_path = ENV.fetch("FONTIST_PATH", nil)
      ENV["FONTIST_PATH"] = File.join(dir, "fontist")
      example.run
    ensure
      ENV["FONTIST_PATH"] = previous_path
    end
  end

  before do
    fonts_dir = File.join(ENV.fetch("FONTIST_PATH"), "fonts", "euphemia_ucas")
    FileUtils.mkdir_p(fonts_dir)
    FileUtils.cp(fixture_font("Euphemia UCAS Regular 2.6.6.ttf"),
                 File.join(fonts_dir, "Euphemia UCAS Regular 2.6.6.ttf"))
    FileUtils.cp(fixture_font("Euphemia UCAS Bold 2.6.6.ttf"),
                 File.join(fonts_dir, "Euphemia UCAS Bold 2.6.6.ttf"))

    # A minimal formulas repo with one formula: the boot phase must not
    # clone one in a test, and the sidecar lookup needs a formula to find.
    formulas_dir = File.join(ENV.fetch("FONTIST_PATH"), "versions", "v5",
                             "formulas", "Formulas")
    FileUtils.mkdir_p(formulas_dir)
    FileUtils.cp(File.join(Fontist.root_path, "spec", "examples", "formulas",
                           "andale.yml"),
                 File.join(formulas_dir, "andale.yml"))

    Fontist.ui.level = :fatal
    Fontist::Global.reset!
    Fontist::Context.forget!
  end

  after do
    Fontist::SystemFont.reset_font_paths_cache
    Fontist::Indexes::FontistIndex.reset_cache
    Fontist::Indexes::UserIndex.reset_cache
    Fontist::Indexes::SystemIndex.reset_cache
    Fontist::Global.reset!
    Fontist::Context.forget!
  end

  def fixture_font(name)
    File.join(Fontist.root_path, "spec", "fixtures", "fonts", name)
  end

  def worker(&block)
    ractor = Ractor.new(&block)
    ractor.respond_to?(:value) ? ractor.value : ractor.take
  rescue Ractor::RemoteError => e
    cause = e.cause || e
    raise cause.class, cause.message
  end

  it "publishes shareable global read-only content (Fontist::Global)" do
    global = Fontist.publish_ractor_state!

    expect(global).to be_a(Fontist::Global)
    expect(Ractor.shareable?(global)).to be true
    expect(global.indexes.keys).to contain_exactly(:fontist, :user, :system)
    expect(global.indexes[:fontist].map { |entry| entry[:path] })
      .to include(a_string_ending_with("/Euphemia UCAS Regular 2.6.6.ttf"))
    expect(global.system_font_paths).to be_an(Array)
    expect(Fontist.global).to equal(global)
  end

  it "is idempotent: publishing again replaces the global content" do
    first = Fontist.publish_ractor_state!
    second = Fontist.publish_ractor_state!

    expect(second).not_to equal(first)
    expect(second.indexes.keys).to eq(first.indexes.keys)
  end

  it "precompiles the Lutaml state-default seeds in the boot phase" do
    definition = if defined?(Lutaml::Model::Serialize::AttributeDefinition)
                   Lutaml::Model::Serialize::AttributeDefinition
                 end
    skip "lutaml without compiled state defaults" unless
      definition&.method_defined?(:walk_state_defaults_name!)

    Fontist.publish_ractor_state!

    models = [Fontist::Manifest, Fontist::Indexes::DefaultFamilyFontIndex]
    models.each do |klass|
      expect(klass.method_defined?(:__init_walk_state_defaults_default, false))
        .to be(true)
    end
  end

  it "publishes a mapping snapshot without freezing the live mapping" do
    # A deferred sequence import keeps the live mapping reachable from the
    # snapshot through the Sequence key of sequence_importable_mappings. A
    # deep_dup copy made shareable froze that live mapping, so the model's
    # later ensure_mappings_imported! raised FrozenError (the omml models).
    model = Class.new(Lutaml::Model::Serializable) do
      import_model_attributes :eg_fontist_probe
      xml do
        root "probe"
        sequence do
          import_model_mappings :eg_fontist_probe
        end
      end
    end

    expect(model.mappings[:xml]).not_to be_frozen
  end

  it "leaves mapping publication to Lutaml after the mapping DSL" do
    # lutaml/lutaml#2164: Lutaml's process_mapping (through
    # publish_ractor_metadata!), declare_serialization_mapping and
    # publish_ractor_metadata! all end in publish_ractor_mappings!; fontist
    # must not publish a second time.
    model = Class.new(Lutaml::Model::Serializable)
    calls = []
    probe = Module.new do
      define_method(:publish_ractor_mappings!) do |*args, **kwargs|
        calls << true
        super(*args, **kwargs)
      end
    end
    model.singleton_class.prepend(probe)
    calls.clear

    calls.clear
    model.publish_ractor_metadata!
    expect(calls.length).to eq(1), "publish_ractor_metadata! republished"

    calls.clear
    model.process_mapping(:json) do
      nil # a format-only mapping still publishes through Lutaml
    end
    expect(calls.length).to eq(1), "process_mapping republished"

    calls.clear
    model.declare_serialization_mapping(:json, :fontist_probe) do
      nil
    end
    expect(calls.length).to eq(1), "declare_serialization_mapping republished"
  end

  it "compiles a self-referential model transformation in a worker" do
    model = Class.new(Lutaml::Model::Serializable) do
      attribute :name, :string
    end
    model.attribute :parent, model

    ractor = Ractor.new(model) do |klass|
      klass.transformation_for(:xml).class.name
    end
    got = ractor.respond_to?(:value) ? ractor.value : ractor.take

    expect(got).to eq("Lutaml::Xml::Transformation")
  end

  it "answers a font manifest lookup in a non-main Ractor" do
    Fontist.publish_ractor_state!

    main = Fontist::Manifest.from_hash({ "Euphemia UCAS" => nil },
                                       locations: true).to_hash
    got = worker do
      Fontist::Manifest.from_hash({ "Euphemia UCAS" => nil },
                                  locations: true).to_hash
    end

    expect(got).to eq(main)
    expect(got["Euphemia UCAS"]["Regular"]["paths"])
      .to include(a_string_ending_with("/Euphemia UCAS Regular 2.6.6.ttf"))
  end

  it "answers weights_for in a non-main Ractor" do
    Fontist.publish_ractor_state!

    main = Fontist::Font.weights_for("Euphemia UCAS")
    got = worker { Fontist::Font.weights_for("Euphemia UCAS") }

    expect(got).to eq(main)
    expect(got.map { |entry| entry[:weight] }).to include(400, 700)
  end

  it "answers the formula lookup in a worker from the published sidecars" do
    Fontist.publish_ractor_state!

    main = Fontist::Formula.find_many("andale mono").map(&:path)
    got = worker do
      Fontist::Formula.find_many("andale mono").map(&:path)
    end

    expect(main).not_to be_empty
    expect(got).to eq(main)
  end

  it "reads the published UI level in a non-main Ractor" do
    Fontist.ui.level = :warn
    Fontist.publish_ractor_state!

    expect(worker { Fontist.ui.level }).to eq(:warn)
  end

  it "refuses a lookup when the boot phase was skipped" do
    expect do
      worker { Fontist::SystemFont.find_styles("Euphemia UCAS") }
    end.to raise_error(Fontist::Context::NotPublishedError,
                       /publish_ractor_state!/)
  end

  it "refuses to publish outside the main Ractor" do
    expect do
      worker do
        Fontist::Global.publish!(
          Fontist::Global.new(settings: nil, system_font_paths: nil,
                              fontist_font_paths: nil, indexes: nil),
        )
      end
    end.to raise_error(Fontist::Errors::GeneralError, /main Ractor/)
  end

  it "keeps memoized class-level state per Ractor" do
    Fontist.publish_ractor_state!

    got = worker do
      Fontist.context.local_set(:probe, :worker)
      [Fontist.context.local_get(:probe),
       Fontist.context.index_entries(:fontist).size,
       Fontist::Native.available?]
    end

    expect(got[0]).to eq(:worker)
    expect(got[1]).to be >= 1
    expect(got[2]).to be(false) # a worker never calls the Rust extension
    expect(Fontist.context.local_get(:probe)).to be_nil
  end

  it "keeps worker-reachable declarations Ractor-shareable" do
    declarations = [
      Fontist::FontOperations::Convert::TARGETS,
      Fontist::FontOperations::Convert::MAGIC,
      Fontist::FontOperations::Pack::FORMATS,
      Fontist::Manifest::FONT_OPTIONS,
      Fontist::ScanRowFonts::SINGLE_FORMATS,
      Fontist::ScanRowFonts::COLLECTION_FORMATS,
      Fontist::Weights::CANONICAL,
      Fontist::Weights::NON_WEIGHT_TOKENS,
      Fontist::FormatMatcher::DESKTOP_FORMATS,
      Fontist::FormatMatcher::WEB_FORMATS,
      Fontist::FormatMatcher::ALL_FORMATS,
      Fontist::PathScanning::FONT_EXTENSIONS,
      Fontist::Formula::NAMESPACES,
      Fontist::Css::DISPLAYS,
      Fontist::Css::Local::CSS_FORMATS,
      Fontist::Import::Google::StaticIdentity::WEIGHT_LABELS,
      Fontist::Import::GoogleImport::REPO_PATH,
      Fontist::CLI::ERROR_TO_STATUS,
      Fontist::Import::Files::FontDetector::FONT_EXTENSIONS,
      Fontist::Import::Files::FontDetector::PLATFORM_SPECIFIC_EXTENSIONS,
      Fontist::Import::Otf::FontFile::COLLECTION_ATTRIBUTES,
      Fontist::Import::RecursiveExtraction::SUPPORTED_FONT_EXTENSIONS,
      Fontist::Import::UpgradeFormulas::ARCHIVE_EXTENSIONS,
      Fontist::Import::UpgradeFormulas::FONT_EXTENSIONS,
      Fontist::Macos::Catalog::CatalogManager::CATALOG_URLS,
      Fontist::MacosFrameworkMetadata::METADATA,
      Fontist::Utils::UserAgent::PROFILES,
      Fontist::WindowsFodMetadata::DATA_PATH,
    ]

    expect(declarations).to all(satisfy { |value| Ractor.shareable?(value) })
  end

  it "refuses main-only mutations in a non-main Ractor" do
    %i[config update fontconfig cache font_install repo_setup repo_update
       repo_remove import_convert index_add index_class_rebuild].each do |name|
      ractor = Ractor.new(name) do |operation|
        case operation
        when :config then Fontist::Config.set(:preferred_family, true)
        when :update then Fontist::Update.call
        when :fontconfig then Fontist::Fontconfig.update
        when :cache then Fontist::Cache::Manager.set("probe", 1)
        when :font_install then Fontist::Font.install("Euphemia UCAS")
        when :repo_setup then Fontist::Repo.setup("probe", "https://example.com/repo.git")
        when :repo_update then Fontist::Repo.update("probe")
        when :repo_remove then Fontist::Repo.remove("probe")
        when :import_convert then Fontist::Import::ConvertFormulas.new.call
        when :index_add then Fontist::Indexes::FontistIndex.new.add_font("probe.ttf")
        when :index_class_rebuild then Fontist::Indexes::DefaultFamilyFontIndex.rebuild
        end
        nil
      rescue StandardError => e
        [e.class.name, e.message]
      end
      value = ractor.respond_to?(:value) ? ractor.value : ractor.take
      error_class, message = value
      expect(error_class).to eq("Fontist::Errors::GeneralError")
      expect(message).to match(/main Ractor/)
    end
  end

  it "runs font operations and typed scan rows in a non-main Ractor" do
    Fontist.publish_ractor_state!

    got = worker do
      font = Fontist.root_path.join(
        "spec/fixtures/fonts/Euphemia UCAS Regular 2.6.6.ttf",
      ).to_s
      bold = Fontist.root_path.join(
        "spec/fixtures/fonts/Euphemia UCAS Bold 2.6.6.ttf",
      ).to_s
      variable = Fontist.root_path.join(
        "spec/fixtures/fonts/MonaSansVF/MonaSansMonoVF[wght].ttf",
      ).to_s

      Dir.mktmpdir("fontist-worker-ops") do |dir|
        convert_out = File.join(dir, "probe.woff2")
        Fontist::FontOperations::Convert.call(font, "woff2", convert_out)

        pack_out = File.join(dir, "probe.ttc")
        Fontist::FontOperations::Pack.call(pack_out, [font, bold])

        instance_out = File.join(dir, "probe-instance.ttf")
        Fontist::FontOperations::Instance.call(
          variable, instance_out, coordinates: { "wght" => 400 }
        )

        manifest = Fontist::Manifest.from_hash(
          { "Euphemia UCAS" => { "styles" => ["Regular"], "format" => "ttf" } },
          locations: true,
        ).to_hash

        [File.size(convert_out).positive?,
         File.size(pack_out).positive?,
         File.size(instance_out).positive?,
         manifest.dig("Euphemia UCAS", "Regular", "paths"),
         Fontist::Weights.canonical_for("Bold"),
         Fontisan.scan([font]).first.class.name]
      end
    end

    expect(got[0..2]).to eq([true, true, true])
    expect(got[3]).to include(
      a_string_ending_with("Euphemia UCAS Regular 2.6.6.ttf"),
    )
    expect(got[4]).to eq(700)
    expect(got[5]).to eq("Fontisan::Reference::ScanRow")
  end

  it "isolates explicit contexts and restores the previous context" do
    first = Fontist::Context.new
    second = Fontist::Context.new
    first.local_set(:probe, :first)
    first.set_setting(:ui_level, :debug)

    expect(Fontist.with_context(first) do
      [Fontist.context.equal?(first),
       Fontist.context.local_get(:probe),
       Fontist.ui.level]
    end).to eq([true, :first, :debug])
    expect(second.local_get(:probe)).to be_nil
    expect(Fontist.context.local_get(:probe)).to be_nil
    expect(Fontist.ui.level).not_to eq(:debug)
  end

  it "accepts an explicit context on public lookups" do
    global = Fontist.publish_ractor_state!
    ctx = Fontist::Context.new(global)

    manifest = Fontist::Manifest.from_hash(
      { "Euphemia UCAS" => nil }, locations: true, context: ctx
    ).to_hash

    expect(manifest["Euphemia UCAS"]["Regular"]["paths"])
      .to include(a_string_ending_with("/Euphemia UCAS Regular 2.6.6.ttf"))
    weights = Fontist::Font.weights_for("Euphemia UCAS", context: ctx)
    expect(weights.map { |entry| entry[:weight] }).to include(400, 700)
    expect(Fontist::SystemFont.find_styles("Euphemia UCAS", context: ctx))
      .not_to be_empty
    expect(Fontist::Formula.find_many("andale mono", context: ctx))
      .not_to be_empty
  end

  it "uses an explicit context setting for formula lookups" do
    formulas_dir = File.join(@dir, "custom_formulas")
    FileUtils.mkdir_p(formulas_dir)
    FileUtils.cp(
      File.join(Fontist.root_path, "spec", "examples", "formulas",
                "andale.yml"),
      File.join(formulas_dir, "andale.yml"),
    )
    ctx = Fontist::Context.new
    ctx.set_setting(:formulas_path, Pathname.new(formulas_dir))

    expect(Fontist::Formula.all_keys(context: ctx)).to eq(["andale"])
  end
end
