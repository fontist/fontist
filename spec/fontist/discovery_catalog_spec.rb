# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Fontist::Discovery::Catalog do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  let(:dir) { @dir }

  def write(relative, bytes = "x")
    path = File.join(dir, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, bytes)
    path
  end

  def normalize(snapshot)
    rows = lambda do |files|
      files.map do |file|
        [file.path, file.stamp.len,
         (file.stamp.modified.to_r * 1_000_000_000).to_i]
      end
    end
    {
      generation: snapshot.generation,
      files: rows.call(snapshot.files),
      added: rows.call(snapshot.added),
      changed: rows.call(snapshot.changed),
      removed: rows.call(snapshot.removed),
    }
  end

  def tier_module(name)
    case name
    when :native then Fontist::Native
    when :ffi then Fontist::Ffi
    else Fontist::RubyTier
    end
  end

  it "scans directories deterministically, skipping .staging and non-font files" do
    a = write("a.ttf", "a")
    nested = write("nested/b.otf", "b")
    explicit = write("loose.dat", "loose")
    write("notes.txt", "ignored")
    write(".staging/staged.ttf", "staged")
    write("nested/.staging/kept.ttc", "kept")

    catalog = described_class.from_dirs([dir])
    catalog.add_file(explicit)
    delta = catalog.refresh

    expect(delta.generation).to eq(1)
    expect(delta.changed).to eq([])
    expect(delta.removed).to eq([])
    # The scan takes the font files in the directory (including a nested
    # .staging folder, only the top-level one is skipped), then explicit files.
    expect(delta.added.map(&:path)).to eq([
                                            a, File.join(dir, "nested", ".staging", "kept.ttc"), nested,
                                            explicit
                                          ])
    expect(delta.empty?).to be(false)
    expect(catalog.paths).to eq(delta.added.map(&:path))
    expect(catalog.len).to eq(4)
    expect(catalog.stamp(a).len).to eq(1)
    expect(catalog.stamp(File.join(File.realpath(dir), "a.ttf")))
      .to eq(catalog.stamp(a))
    expect(catalog.stamp(File.join(dir, "notes.txt"))).to be_nil
    expect(catalog.entries).to eq([])
  end

  it "keeps directory order across sources and faces collection order" do
    first = write("first/z.ttf", "1")
    first_a = write("first/a.ttf", "1")
    second = write("second/b.ttf", "2")
    catalog = described_class.from_dirs([File.join(dir, "second"),
                                         File.join(dir, "first")])
    delta = catalog.refresh

    expect(delta.added.map(&:path)).to eq([second, first_a, first])
  end

  it "orders directory files component-wise like Rust PathBuf" do
    nested = write("a/b.ttf", "1")
    flat = write("a.ttf", "2")
    catalog = described_class.from_dirs([dir])
    expect(catalog.refresh.added.map(&:path)).to eq([nested, flat])
  end

  it "reports added, changed and removed files with a stable generation" do
    a = write("a.ttf", "one")
    b = write("nested/b.otf", "two")
    catalog = described_class.from_dirs([dir])

    first = catalog.refresh
    expect(first.generation).to eq(1)
    expect(first.added.map(&:path)).to eq([a, b])

    quiet = catalog.refresh
    expect(quiet.empty?).to be(true)
    expect(quiet.generation).to eq(1)
    expect(catalog.generation).to eq(1)

    c = write("c.otc", "three")
    added = catalog.refresh
    expect(added.generation).to eq(2)
    expect(added.added.map(&:path)).to eq([c])
    expect(added.changed).to eq([])
    expect(added.removed).to eq([])

    File.binwrite(a, "a-longer")
    changed = catalog.refresh
    expect(changed.generation).to eq(3)
    expect(changed.changed.map(&:path)).to eq([a])
    expect(changed.changed.first.stamp.len).to eq(8)
    expect(changed.added).to eq([])
    expect(changed.removed).to eq([])

    timestamp = Time.at(1_700_000_000)
    File.utime(timestamp, timestamp, b)
    mtime_changed = catalog.refresh
    expect(mtime_changed.generation).to eq(4)
    expect(mtime_changed.changed.map(&:path)).to eq([b])
    expect(mtime_changed.changed.first.stamp.modified).to eq(timestamp.utc)

    File.unlink(c)
    removed = catalog.refresh
    expect(removed.generation).to eq(5)
    expect(removed.removed.map(&:path)).to eq([c])
    expect(removed.removed.first.stamp.len).to eq(5)
    expect(removed.added).to eq([])
    expect(removed.changed).to eq([])
    expect(catalog.len).to eq(2)
  end

  it "picks up a missing directory and deduplicates explicit files" do
    listed = write("service/private-font", "font-bytes")
    catalog = described_class.new
    catalog.add_dir(File.join(dir, "not-yet"))
    catalog.add_file(listed)
    catalog.add_file(listed)

    first = catalog.refresh
    expect(first.generation).to eq(1)
    expect(first.added.map(&:path)).to eq([listed])
    expect(catalog.source_files).to eq([listed])

    later = write("not-yet/later.ttf", "later")
    second = catalog.refresh
    expect(second.generation).to eq(2)
    expect(second.added.map(&:path)).to eq([later])

    # Explicit files are deduplicated against scanned directories: the
    # directory occurrence keeps its position and the explicit duplicate is
    # skipped, while an explicit file without a font extension still joins.
    both = described_class.from_dirs([dir])
    both.add_file(later)
    both.add_file(listed)
    files = both.refresh.added.map(&:path)
    expect(files).to eq([later, listed])
    expect(files.count(later)).to eq(1)
  end

  it "skips missing explicit files and restarts after reset!" do
    a = write("a.ttf", "a")
    catalog = described_class.new
    catalog.add_file(File.join(dir, "missing.ttf"))
    catalog.add_file(a)

    expect(catalog.refresh.added.map(&:path)).to eq([a])
    catalog.reset!
    expect(catalog.generation).to eq(0)
    expect(catalog.empty?).to be(true)

    second = catalog.refresh
    expect(second.generation).to eq(1)
    expect(second.added.map(&:path)).to eq([a])
  end

  it "reads faces when asked" do
    font = File.expand_path("../examples/fonts/DejaVuSerif.ttf", __dir__)
    FileUtils.cp(font, File.join(dir, "DejaVuSerif.ttf"))
    catalog = described_class.from_dirs([dir], read_faces: true)
    delta = catalog.refresh

    file = delta.added.first
    expect(file.path).to eq(File.join(dir, "DejaVuSerif.ttf"))
    expect(file.faces).not_to be_empty
    face = file.faces.first
    expect(face[:path]).to eq(file.path)
    if Fontist::Engine.tier == :ruby
      # The Ruby reference tier has no font reader on this surface: one
      # path-only row per file (like fontist-rs without fontisan-engine).
      expect(face[:family_name]).to eq("")
    else
      expect(face[:family_name]).to eq("DejaVu Serif")
      expect(face[:postscript_name]).to eq("DejaVuSerif")
    end
    expect(catalog.entries).to eq(file.faces)
  end

  it "builds a catalog from the platform font folders of an env" do
    env = {
      os: "unix",
      root: dir,
      home: File.join(dir, "no-home"),
      fontconfig_file: File.join(dir, "no-fonts.conf"),
      xdg_config_home: File.join(dir, "no-config"),
    }
    font = File.join(dir, "usr", "share", "fonts", "env.ttf")
    FileUtils.mkdir_p(File.dirname(font))
    File.write(font, "env-font")

    catalog = described_class.from_env(env)
    delta = catalog.refresh
    expect(delta.added.map do |file|
      File.basename(file.path)
    end).to eq(["env.ttf"])
    expect(File.file?(delta.added.first.path)).to be(true)
  end

  describe "platform listing" do
    it "adds the Ruby reference tier's platform files after folder sources, deduplicated" do
      folder_font = write("folder.ttf", "folder")
      platform_only = write("service/private-font", "platform")
      listing = Fontist::PlatformListing.new(
        available: true, fonts: [],
        files: [platform_only, folder_font, platform_only]
      )
      allow(Fontist::RubyTier).to receive(:platform_listing).and_return(listing)

      state = Fontist::RubyTier.catalog_refresh(
        dirs: [dir], platform: true, previous: [], generation: 0,
      )

      expect(state.platform_available).to be(true)
      expect(state.files.map(&:path)).to eq([folder_font, platform_only])
      expect(state.added.map(&:path)).to eq([folder_font, platform_only])
    end

    it "ignores platform files when platform listing is not requested" do
      folder_font = write("folder.ttf", "folder")
      platform_only = write("service/private-font", "platform")
      listing = Fontist::PlatformListing.new(
        available: true, fonts: [], files: [platform_only],
      )
      allow(Fontist::RubyTier).to receive(:platform_listing).and_return(listing)

      state = Fontist::RubyTier.catalog_refresh(
        dirs: [dir], platform: false, previous: [], generation: 0,
      )

      expect(state.files.map(&:path)).to eq([folder_font])
    end
  end

  it "answers catalog scanning and deltas identically on every available tier" do
    tiers = Fontist::Engine.available_tiers.map { |name| tier_module(name) }
    expect(tiers).to include(Fontist::RubyTier)

    a = write("a.ttf", "one")
    b = write("sub/b.otf", "two")
    write("notes.txt", "ignored")

    first = tiers.to_h do |tier|
      snapshot = tier.catalog_refresh(
        dirs: [dir], platform: false, previous: [], generation: 0,
      )
      [tier, snapshot]
    end
    expect(first.values.map do |snapshot|
      normalize(snapshot)
    end.uniq.size).to eq(1)

    File.binwrite(a, "one-longer")
    File.unlink(b)
    c = write("c.otc", "three")

    deltas = first.map do |tier, previous|
      snapshot = tier.catalog_refresh(
        dirs: [dir], platform: false, previous: previous.files,
        generation: previous.generation
      )
      [tier, normalize(snapshot)]
    end
    expect(deltas.map(&:last).uniq.size).to eq(1)
    delta = deltas.first.last
    expect(delta[:generation]).to eq(2)
    expect(delta[:added].map(&:first)).to eq([c])
    expect(delta[:changed].map(&:first)).to eq([a])
    expect(delta[:removed].map(&:first)).to eq([b])
  end
end
