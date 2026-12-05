require "spec_helper"

RSpec.describe Fontist::Indexes::FormulaKeyToPath do
  # fontist/fontist#584: Formula.from_file warns and returns nil for a formula
  # it cannot load. An index entry that passed that nil through ended an
  # install with NoMethodError on nil.platforms instead of a font error.
  around do |example|
    original = Fontist.formulas_path
    Dir.mktmpdir do |dir|
      @formulas_dir = Pathname.new(dir)
      Fontist.formulas_path = @formulas_dir
      example.run
      Fontist.formulas_path = original
    end
  end

  def write_formula(filename, content)
    File.write(@formulas_dir.join(filename), content)
    filename
  end

  let(:loadable) do
    example = File.expand_path("../../examples/formulas/andale.yml", __dir__)
    write_formula("loadable.yml", File.read(example))
  end
  let(:broken) { write_formula("broken.yml", "fonts:\n- name: [unterminated\n") }

  it "skips a formula that fails to load instead of passing nil through" do
    loadable
    broken
    entry = described_class.new(key: "f", formula_path: %w[loadable.yml broken.yml])

    formulas = entry.to_full

    expect(formulas).to all(be_a(Fontist::Formula))
    expect(formulas.map { |f| File.basename(f.path) }).to eq(["loadable.yml"])
  end

  it "returns an empty list when every formula of the entry fails to load" do
    broken
    entry = described_class.new(key: "f", formula_path: ["broken.yml"])

    expect(entry.to_full).to eq([])
  end
end
