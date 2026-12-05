require "spec_helper"

RSpec.describe Fontist::SystemIndexFontCollection do
  # fontist/fontist#554: rebuild_with_lock adopts an on-disk index written
  # within the last 60 seconds, to let concurrent processes share one scan.
  # A rebuild requested because a font was just installed (build(forced: true)
  # from add_font) must not adopt: that index predates the install, so the
  # new font never entered it and the next locate raised MissingFontError
  # for a font that had installed fine.
  describe "a rebuild inside the adoption window" do
    let(:dir) { Dir.mktmpdir }
    let(:index_path) { File.join(dir, "index.yml") }
    let(:paths) { [installed_font("overpass-regular.otf")] }
    let(:collection) do
      described_class.from_file(path: index_path, paths_loader: -> { paths })
    end

    def installed_font(filename)
      File.join(dir, filename).tap do |path|
        FileUtils.cp(File.join("spec", "examples", "fonts", filename), path)
      end
    end

    def family_paths(collection)
      Array(collection.fonts).map { |font| File.basename(font.path) }.sort
    end

    it "forced: the just-installed font enters the index" do
      collection.build(forced: true)
      expect(family_paths(collection)).to eq(["overpass-regular.otf"])

      # The next install lands inside the window of the previous write.
      paths << installed_font("overpass-mono-regular.otf")
      collection.build(forced: true)

      expect(family_paths(collection))
        .to eq(%w[overpass-mono-regular.otf overpass-regular.otf])
      expect(family_paths(described_class.from_file(path: index_path, paths_loader: -> { paths })))
        .to include("overpass-mono-regular.otf")
    end

    it "unforced: a scan written seconds ago is adopted as it is" do
      collection.build(forced: true)
      paths << installed_font("overpass-mono-regular.otf")

      other = described_class.from_file(path: index_path, paths_loader: -> { paths })
      other.build

      expect(family_paths(other)).to eq(["overpass-regular.otf"])
    end
  end
end
