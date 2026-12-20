require "spec_helper"

RSpec.describe "Fontist::Native typed results" do
  def triples(entries)
    entries.map { |entry| [entry.family_name, entry.style_type, entry.weight] }
  end

  let(:formula_yaml) do
    <<~YAML
      name: nacelle
      schema_version: 5
      resources:
        nacelle:
          urls: [https://example.invalid/nacelle.zip]
          sha256: #{'0' * 64}
          format: otf
      fonts:
      - name: Nacelle
        styles:
        - family_name: Nacelle
          type: Regular
          font: Nacelle-Regular.otf
          formats: [otf]
          weight: 400
      - name: Nacelle SemiBold
        styles:
        - family_name: Nacelle SemiBold
          type: Regular
          font: Nacelle-SemiBold.otf
          formats: [otf]
          weight: 600
    YAML
  end

  describe ".declared_weights_from_yaml" do
    it "returns a DeclaredWeights keyed by family and style type" do
      skip "fontist native extension unavailable" unless Fontist::Native.available?

      weights = Fontist::Native.declared_weights_from_yaml(formula_yaml)

      expect(weights).to be_a(Fontist::DeclaredWeights)
      expect(weights.for("Nacelle", "Regular")).to eq(400)
      expect(weights.for("Nacelle SemiBold", "Regular")).to eq(600)
      expect(weights.for("Nacelle", "Italic")).to be_nil
      expect(triples(weights.entries))
        .to contain_exactly(["nacelle", "regular", 400],
                            ["nacelle semibold", "regular", 600])
    end

    it "matches the declarations the Ruby tier walks" do
      skip "fontist native extension unavailable" unless Fontist::Native.available?

      formula = Fontist::Formula.from_yaml(formula_yaml)
      weights = Fontist::Native.declared_weights_from_yaml(formula_yaml)
      ruby = Fontist::DeclaredWeights.new(
        formula.all_fonts.flat_map(&:styles).select(&:weight)
          .map { |style| [style.family_name, style.type, style.weight] },
      )

      expect(triples(weights.entries).sort).to eq(triples(ruby.entries).sort)
    end
  end

  describe ".build_indexes" do
    it "returns a BuildResult with the three maps and unreadable entries" do
      skip "fontist native extension unavailable" unless Fontist::Native.available?

      files = {
        "nacelle.yml" => formula_yaml,
        "broken.yml" => "[]",
      }
      result = Fontist::Native.build_indexes(files, "/formulas/")

      expect(result).to be_a(Fontist::Indexes::BuildResult)
      expect(result.default_family).to eq(
        "nacelle" => ["nacelle.yml"],
        "nacelle semibold" => ["nacelle.yml"],
      )
      expect(result.preferred_family).to eq(
        "nacelle" => ["nacelle.yml"],
        "nacelle semibold" => ["nacelle.yml"],
      )
      expect(result.filename).to eq(
        "Nacelle-Regular.otf" => ["nacelle.yml"],
        "Nacelle-SemiBold.otf" => ["nacelle.yml"],
      )
      expect(result.unreadable.map(&:path)).to eq(["broken.yml"])
      expect(result.unreadable.first).to be_a(Fontist::Indexes::UnreadableEntry)
      expect(result.unreadable.first.message).not_to be_empty
    end
  end
end
