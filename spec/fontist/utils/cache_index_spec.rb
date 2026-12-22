require "spec_helper"
require "fontist/utils/cache"

RSpec.describe Fontist::Utils::CacheIndex do
  it "persists deletions and renames through to_file" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "map.yml")
      map = described_class.new
      map["https://x/a"] = "d1/a"
      map["https://x/b"] = "d2/b"
      map.to_file(path)

      loaded = described_class.from_file(path)
      expect(loaded.delete("https://x/a")).to eq("d1/a")
      loaded["https://x/b"] = "d3/b"
      loaded.to_file(path)

      reloaded = described_class.from_file(path)
      expect(reloaded["https://x/a"]).to be_nil
      expect(reloaded["https://x/b"]).to eq("d3/b")
      expect(reloaded.items.size).to eq(1)
    end
  end
end
