# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "pathname"

RSpec.describe "Platform font listing" do
  def rust_tiers
    { native: Fontist::Native, ffi: Fontist::Ffi }.select do |_name, tier|
      tier.available?
    end
  end

  def current_platform
    Fontist::Discovery.current_os
  end

  it "reports unavailable with empty lists on the Ruby reference tier" do
    listing = Fontist::RubyTier.platform_listing
    expect(listing.available?).to be(false)
    expect(listing.fonts).to eq([])
    expect(listing.files).to eq([])
  end

  it "matches the selected tier's platform listing" do
    listing = Fontist::Discovery.platform_listing
    expected = Fontist::Engine.tier_module.platform_listing
    expect(listing.available?).to eq(expected.available?)
    expect(listing.fonts).to eq(expected.fonts)
    expect(listing.files).to eq(expected.files)
  end

  it "opts system font paths into platform listing, deduplicated and sorted" do
    Dir.mktmpdir do |dir|
      folder = File.join(dir, "folder.ttf")
      File.write(folder, "folder")
      platform_only = File.join(dir, "service.ttf")
      File.write(platform_only, "platform")
      allow(Fontist::Discovery).to receive(:platform_files)
        .and_return([platform_only, folder, platform_only])
      allow(Fontist::SystemFont).to receive(:system_font_folder_paths)
        .and_return([folder])
      allow(Fontist::SystemFont).to receive(:load_fontist_font_paths)
        .and_return([])
      Fontist::SystemFont.reset_font_paths_cache

      Fontist.platform_fonts = true
      expect(Fontist::SystemFont.load_system_font_paths)
        .to eq([folder, platform_only])
      expect(Fontist::SystemFont.font_paths).to eq([folder, platform_only])

      Fontist.platform_fonts = false
      expect(Fontist::SystemFont.load_system_font_paths).to eq([folder])
    ensure
      Fontist.platform_fonts = false
    end
  end

  it "defaults to off so folder discovery is unchanged" do
    previous = ENV.delete("FONTIST_PLATFORM_FONTS")
    Fontist::Context.current.local_delete(:"setting.platform_fonts")
    expect(Fontist.platform_fonts?).to be(false)
  ensure
    ENV["FONTIST_PLATFORM_FONTS"] = previous if previous
    Fontist.platform_fonts = false
  end

  it "opts in from FONTIST_PLATFORM_FONTS" do
    previous = ENV.fetch("FONTIST_PLATFORM_FONTS", nil)
    Fontist::Context.current.local_delete(:"setting.platform_fonts")
    ENV["FONTIST_PLATFORM_FONTS"] = "1"
    expect(Fontist.platform_fonts?).to be(true)
    Fontist.platform_fonts = false
    expect(Fontist.platform_fonts?).to be(false)
  ensure
    ENV["FONTIST_PLATFORM_FONTS"] = previous
    Fontist.platform_fonts = false
  end

  context "on a platform with a native listing source" do
    before do
      skip "Unix platforms have no platform font service listing" unless
        %w[macos windows].include?(current_platform)
    end

    it "lists the platform's installed fonts through every available Rust tier" do
      tiers = rust_tiers
      if tiers.empty?
        expect(Fontist::Discovery.platform_available?).to be(false)
        expect(Fontist::Discovery.platform_files).to eq([])
        next
      end

      tiers.each do |name, tier|
        listing = tier.platform_listing
        # The released platform builds enable the host feature; a binary
        # built without it degrades to unavailable rather than failing.
        next unless listing.available?

        expect(listing.available?).to be(true), "#{name} available"
        expect(listing.fonts).not_to be_empty, "#{name} lists fonts"
        expect(listing.fonts).to eq(tier.platform_listing.fonts),
                                 "#{name} listing is deterministic"

        paths = listing.fonts.map { |face| face[:path] }
        expect(paths.all? { |path| Pathname.new(path).absolute? }).to be(true)
        expect(paths.any? { |path| File.file?(path) }).to be(true)
        expect(listing.fonts.any? do |face|
          !face[:family_name].to_s.empty? && !face[:type].to_s.empty?
        end).to be(true)
        expect(listing.fonts.any? { |face| face[:postscript_name] }).to be(true)

        files = listing.files
        expect(files).not_to be_empty
        expect(files).to eq(files.uniq)
        expect(files).to eq(tier.platform_listing.files)
        expect(files - paths).to eq([])
      end
    end

    it "integrates platform files into a catalog, deduplicated against explicit files" do
      tiers = rust_tiers.select do |_name, tier|
        tier.platform_listing.available?
      end
      skip "no Rust tier with platform listing is built" if tiers.empty?

      Dir.mktmpdir do |dir|
        tiers.each do |name, tier|
          listing = tier.platform_listing
          existing = listing.files.find { |path| File.file?(path) }
          expect(existing).not_to be_nil, "#{name} lists a readable file"

          state = tier.catalog_refresh(
            dirs: [String.new(dir)], files: [existing], platform: true,
            previous: [], generation: 0
          )
          paths = state.files.map(&:path)

          expect(state.platform_available).to be(true)
          expect(paths.count(existing)).to eq(1)
          expect(paths - listing.files).to eq([])
          expect(paths.any? { |path| !File.file?(path) }).to be(false)
          expect(paths).to eq(paths.uniq)
          expect(state.added.map(&:path)).to eq(paths)
        end

        # The selected tier's catalog over a folder and the platform service
        # deduplicates files the folder already scanned.
        selected = Fontist::Engine.tier_module
        catalog = Fontist::Discovery::Catalog.from_dirs([String.new(dir)])
        catalog.with_platform_listing
        delta = catalog.refresh
        expect(catalog.paths).to eq(catalog.paths.uniq)
        expect(delta.added.map(&:path)).to eq(catalog.paths)
        if selected.platform_listing.available?
          expect(delta.generation).to eq(1)
          expect(catalog.platform_available?).to be(true)
          expect(catalog.paths).to eq(
            selected.platform_listing.files.select { |path| File.file?(path) },
          )
        else
          expect(delta.generation).to eq(0)
          expect(delta.empty?).to be(true)
          expect(catalog.platform_available?).to be(false)
          expect(catalog.paths).to eq([])
        end
      end
    end
  end
end
