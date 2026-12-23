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
    unless defined?(Ractor) && Ractor.respond_to?(:main?)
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
    fonts_dir = File.join(ENV.fetch("FONTIST_PATH"), "fonts", "arial")
    FileUtils.mkdir_p(fonts_dir)
    FileUtils.cp(fixture_font("Arial.ttf"), File.join(fonts_dir, "Arial.ttf"))
    FileUtils.cp(fixture_font("ArialBd.ttf"),
                 File.join(fonts_dir, "ArialBd.ttf"))

    # An empty formulas repo: the boot phase must not clone one in a test.
    FileUtils.mkdir_p(File.join(ENV.fetch("FONTIST_PATH"), "versions", "v5",
                                "formulas", "Formulas"))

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
    Ractor.new(&block).value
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
      .to include(a_string_ending_with("/fonts/arial/Arial.ttf"))
    expect(global.system_font_paths).to be_an(Array)
    expect(Fontist.global).to equal(global)
  end

  it "is idempotent: publishing again replaces the global content" do
    first = Fontist.publish_ractor_state!
    second = Fontist.publish_ractor_state!

    expect(second).not_to equal(first)
    expect(second.indexes.keys).to eq(first.indexes.keys)
  end

  it "answers a font manifest lookup in a non-main Ractor" do
    Fontist.publish_ractor_state!

    main = Fontist::Manifest.from_hash({ "Arial" => nil },
                                       locations: true).to_hash
    got = worker do
      Fontist::Manifest.from_hash({ "Arial" => nil }, locations: true).to_hash
    end

    expect(got).to eq(main)
    expect(got["Arial"]["Regular"]["paths"])
      .to include(a_string_ending_with("/fonts/arial/Arial.ttf"))
  end

  it "answers weights_for in a non-main Ractor" do
    Fontist.publish_ractor_state!

    main = Fontist::Font.weights_for("Arial")
    got = worker { Fontist::Font.weights_for("Arial") }

    expect(got).to eq(main)
    expect(got.map { |entry| entry[:weight] }).to include(400, 700)
  end

  it "answers the formula lookup in a worker from the published sidecars" do
    Fontist.publish_ractor_state!

    main = Fontist::Formula.find_many("arial").map(&:path)
    got = worker { Fontist::Formula.find_many("arial").map(&:path) }

    expect(got).to eq(main)
  end

  it "reads the published UI level in a non-main Ractor" do
    Fontist.ui.level = :warn
    Fontist.publish_ractor_state!

    expect(worker { Fontist.ui.level }).to eq(:warn)
  end

  it "refuses a lookup when the boot phase was skipped" do
    expect do
      worker { Fontist::SystemFont.find_styles("Arial") }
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
end
