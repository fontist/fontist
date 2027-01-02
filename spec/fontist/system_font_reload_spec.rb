# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "yaml"
require "pathname"

RSpec.describe "Fontist::SystemFont.reload" do
  include_context "fresh home"

  let(:fixtures) { Fontist.root_path.join("spec", "fixtures", "fonts") }
  let(:system_dir) { File.join(temp_dir, "system_fonts") }
  let(:system_file) { File.join(temp_dir, "system.yml") }

  def write_system_config
    pattern = File.join(system_dir, "**", "*.{ttf,otf,ttc,otc}")
    config = {
      "system" => %w[macos linux windows unix].to_h do |os|
        [os, { "paths" => [pattern] }]
      end,
    }
    File.write(system_file, YAML.dump(config))
  end

  def install_font(source, relative, base = system_dir)
    dest = File.join(base, relative)
    FileUtils.mkdir_p(File.dirname(dest))
    FileUtils.cp(source, dest)
    dest
  end

  before do
    FileUtils.mkdir_p(system_dir)
    write_system_config
    allow(Fontist).to receive(:system_file_path).and_return(system_file)
    allow(Fontist::Fontconfig).to receive(:invalidate_cache!).and_return(false)
    Fontist.platform_fonts = false
    Fontist::SystemFont.reset_reload_state!
  end

  after do
    Fontist::SystemFont.disable_find_styles_cache
    Fontist::SystemFont.reset_reload_state!
    Fontist.platform_fonts = false
  end

  it "reports added, changed and removed files with a stable generation" do
    first_path = install_font(fixtures.join("DejaVuSerif.ttf"),
                              "DejaVuSerif.ttf")
    baseline = Fontist::SystemFont.reload(platform: false)
    expect(baseline.generation).to eq(1)
    expect(baseline.added.map(&:path)).to eq([first_path])
    expect(baseline.changed).to eq([])
    expect(baseline.removed).to eq([])
    expect(baseline.empty?).to be(false)

    quiet = Fontist::SystemFont.reload(platform: false)
    expect(quiet.empty?).to be(true)
    expect(quiet.generation).to eq(1)
    expect(Fontist::SystemFont.reload_generation).to eq(1)

    second_path = install_font(fixtures.join("overpass-bold.otf"),
                               "nested/Overpass-Bold.otf")
    added = Fontist::SystemFont.reload(platform: false)
    expect(added.generation).to eq(2)
    expect(added.added.map(&:path)).to eq([second_path])
    expect(added.changed).to eq([])
    expect(added.removed).to eq([])

    File.binwrite(first_path, "a-longer-file")
    changed = Fontist::SystemFont.reload(platform: false)
    expect(changed.generation).to eq(3)
    expect(changed.changed.map(&:path)).to eq([first_path])
    expect(changed.changed.first.stamp.len).to eq(File.size(first_path))
    expect(changed.added).to eq([])
    expect(changed.removed).to eq([])

    timestamp = Time.at(1_700_000_000)
    File.utime(timestamp, timestamp, second_path)
    mtime_changed = Fontist::SystemFont.reload(platform: false)
    expect(mtime_changed.generation).to eq(4)
    expect(mtime_changed.changed.map(&:path)).to eq([second_path])
    expect(mtime_changed.changed.first.stamp.modified).to eq(timestamp.utc)

    File.unlink(first_path)
    removed = Fontist::SystemFont.reload(platform: false)
    expect(removed.generation).to eq(5)
    expect(removed.removed.map(&:path)).to eq([first_path])
    expect(removed.removed.first.stamp.len).to eq(13)
    expect(removed.added).to eq([])
    expect(removed.changed).to eq([])
  end

  it "is also reachable as Fontist::Discovery.reload" do
    path = install_font(fixtures.join("DejaVuSerif.ttf"), "DejaVuSerif.ttf")
    reload = Fontist::Discovery.reload(platform: false)
    expect(reload.added.map(&:path)).to eq([path])
    expect(reload.generation).to eq(1)
  end

  it "reflects a change again after reset_reload_state!" do
    path = install_font(fixtures.join("DejaVuSerif.ttf"), "DejaVuSerif.ttf")
    expect(Fontist::SystemFont.reload(platform: false).added.map(&:path))
      .to eq([path])
    expect(Fontist::SystemFont.reload(platform: false).empty?).to be(true)

    Fontist::SystemFont.reset_reload_state!
    expect(Fontist::SystemFont.reload_generation).to eq(0)
    again = Fontist::SystemFont.reload(platform: false)
    expect(again.generation).to eq(1)
    expect(again.added.map(&:path)).to eq([path])
  end

  it "invalidates the system index and find_styles cache after a delta" do
    dejavu = install_font(fixtures.join("DejaVuSerif.ttf"), "DejaVuSerif.ttf")
    expect(Fontist::SystemFont.reload(platform: false).added.map(&:path))
      .to eq([dejavu])

    Fontist::SystemFont.enable_find_styles_cache
    expect(Fontist::SystemFont.find_styles("DejaVu Serif")&.map(&:path))
      .to eq([dejavu])

    overpass = install_font(fixtures.join("overpass-bold.otf"),
                            "Overpass-Bold.otf")
    delta = Fontist::SystemFont.reload(platform: false)
    expect(delta.added.map(&:path)).to eq([overpass])
    expect(Fontist::SystemFont.find_styles("Overpass")&.map(&:path))
      .to include(overpass)
    expect(Fontist::Indexes::SystemIndex.instance.find("Overpass")&.map(&:path))
      .to include(overpass)

    File.unlink(dejavu)
    removed = Fontist::SystemFont.reload(platform: false)
    expect(removed.removed.map(&:path)).to eq([dejavu])
    expect(Fontist::SystemFont.find_styles("DejaVu Serif")).to be_nil
  end

  it "tracks Fontist-managed and user-location fonts and refreshes their indexes" do
    user_dir = Pathname.new(ENV.fetch("FONTIST_USER_FONTS_PATH"))
    # Warm the empty indexes so the reload must refresh loaded collections.
    expect(Fontist::Indexes::FontistIndex.instance.find("DejaVu Serif")).to be_nil
    expect(Fontist::Indexes::UserIndex.instance.find("Overpass")).to be_nil
    Fontist::SystemFont.reload(platform: false)

    fontist_font = install_font(fixtures.join("DejaVuSerif.ttf"),
                                "managed.ttf", Fontist.fonts_path.to_s)
    user_font = install_font(fixtures.join("overpass-bold.otf"),
                             "usercopy.otf", user_dir.to_s)

    delta = Fontist::SystemFont.reload(platform: false)
    expect(delta.generation).to eq(1)
    expect(delta.added.map(&:path)).to eq([fontist_font, user_font])
    expect(Fontist::Indexes::FontistIndex.instance.find("DejaVu Serif")
      &.map(&:path)).to include(fontist_font)
    expect(Fontist::Indexes::UserIndex.instance.find("Overpass")
      &.map(&:path)).to include(user_font)

    File.unlink(fontist_font)
    File.unlink(user_font)
    removal = Fontist::SystemFont.reload(platform: false)
    expect(removal.removed.map(&:path)).to eq([fontist_font, user_font])
    expect(Fontist::Indexes::FontistIndex.instance.find("DejaVu Serif")).to be_nil
    expect(Fontist::Indexes::UserIndex.instance.find("Overpass")).to be_nil
  end

  it "invalidates the fontconfig cache only when the delta is non-empty" do
    Fontist::SystemFont.reload(platform: false)
    expect(Fontist::Fontconfig).not_to have_received(:invalidate_cache!)

    install_font(fixtures.join("DejaVuSerif.ttf"), "DejaVuSerif.ttf")
    Fontist::SystemFont.reload(platform: false)
    expect(Fontist::Fontconfig).to have_received(:invalidate_cache!).once

    Fontist::SystemFont.reload(platform: false)
    expect(Fontist::Fontconfig).to have_received(:invalidate_cache!).once
  end

  it "refreshes a loaded legacy SystemIndex collection" do
    dejavu = install_font(fixtures.join("DejaVuSerif.ttf"), "DejaVuSerif.ttf")
    Fontist::SystemFont.reload(platform: false)
    legacy = Fontist::SystemIndex.system_index
    expect(legacy.find("DejaVu Serif", nil)&.map(&:path)).to include(dejavu)

    overpass = install_font(fixtures.join("overpass-bold.otf"),
                            "Overpass-Bold.otf")
    Fontist::SystemFont.reload(platform: false)

    expect(Fontist::SystemIndex.system_index.find("Overpass", nil)
      &.map(&:path)).to include(overpass)
  end
end

RSpec.describe "Fontist::Fontconfig.invalidate_cache!" do
  it "runs fc-cache only when Fontist's config exists and fontconfig is installed" do
    Dir.mktmpdir do |config_home|
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("XDG_CONFIG_HOME")
        .and_return(config_home)
      allow(Fontist::Utils::System).to receive(:fontconfig_installed?)
        .and_return(true)
      allow(Fontist::Helpers).to receive(:run)

      expect(Fontist::Fontconfig.invalidate_cache!).to be(false)

      config = File.join(config_home, "fontconfig", "conf.d",
                         "10-fontist.conf")
      FileUtils.mkdir_p(File.dirname(config))
      File.write(config, "<fontconfig/>")

      expect(Fontist::Fontconfig.invalidate_cache!).to be(true)
      expect(Fontist::Helpers).to have_received(:run).with("fc-cache -f")
    end
  end
end
