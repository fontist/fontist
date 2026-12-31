require "spec_helper"
require "open3"
require "rbconfig"
require "tmpdir"

# fontist/fontist#626: Index.rebuild routes through Fontist::Engine.build_indexes
# when a Rust kernel tier is available. The Rust rebuild and the Ruby rebuild
# must write the same three index files, byte for byte, over the formula
# corpus — on every available tier.
RSpec.describe "Native index rebuild parity" do
  let(:formulas) do
    Fontist.root_path.join("spec", "fixtures", "formulas", "Formulas").to_s
  end
  let(:child) do
    Fontist.root_path.join("spec", "support", "native_rebuild_child.rb").to_s
  end

  def rebuild_dump(dir, tier:)
    home = File.join(dir, "#{tier}-home")
    out = File.join(dir, "#{tier}.marshal")
    env = { "FONTIST_PATH" => home,
            "FONTIST_PURE_RUBY" => tier == :ruby ? "1" : nil,
            "FONTIST_NATIVE" => nil,
            "FONTIST_FFI" => nil,
            "FONTIST_ENGINE" => tier == :ffi ? "ffi" : nil,
            "FONTIST_ENGINE_STRICT" => tier == :ffi ? "1" : nil }
    stdout, stderr, status = Open3.capture3(
      env, RbConfig.ruby, "-I", Fontist.root_path.join("lib").to_s,
      child, formulas, out
    )
    raise "child failed: #{stderr}#{stdout}" unless status.success?

    out
  end

  def available_tiers
    tiers = [:ruby]
    tiers << :native if Fontist::Native.available?
    tiers << :ffi if Fontist::Ffi.available?
    tiers
  end

  it "writes the same index files as the Ruby rebuild on every available tier" do
    tiers = available_tiers
    expect(tiers).to include(:ruby)

    Dir.mktmpdir("index-parity") do |dir|
      ruby_out = rebuild_dump(dir, tier: :ruby)
      ruby_dump = Marshal.load(File.binread(ruby_out))

      tiers.drop(1).each do |tier|
        out = rebuild_dump(dir, tier: tier)
        expect(File.binread(out)).to eq File.binread(ruby_out)
      end

      expect(ruby_dump.fetch("formula_index.default_family.yml"))
        .to include("adobe arabic:")
    end
  end
end
