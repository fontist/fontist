require "spec_helper"

RSpec.describe Fontist::Utils::SafeFilename do
  # fontist/fontist#586: Google serves some variable instances under names
  # longer than a filesystem accepts; the written file and every name the
  # gem compares against it must take the same cut.
  let(:stem) { "a" * 259 }
  let(:long_name) { "#{stem}.ttf" }

  it "keeps a name that fits" do
    expect(described_class.truncate("Roboto-Regular.ttf")).to eq("Roboto-Regular.ttf")
  end

  it "cuts a long name to 255 characters and keeps the extension" do
    cut = described_class.truncate(long_name)

    expect(cut.length).to eq(255)
    expect(cut).to end_with(".ttf")
    expect(long_name).to start_with(cut.delete_suffix(".ttf"))
  end

  it "is idempotent" do
    expect(described_class.truncate(described_class.truncate(long_name)))
      .to eq(described_class.truncate(long_name))
  end
end
