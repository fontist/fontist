require "spec_helper"

RSpec.describe "font restrictions" do
  describe Fontist::Embedding do
    it "decodes OS/2 fsType bits into restriction labels" do
      expect(described_class.restrictions(0)).to eq([])
      expect(described_class.restrictions(0x0002)).to eq(["restricted-license"])
      expect(described_class.restrictions(0x0004)).to eq(["preview-print"])
      expect(described_class.restrictions(0x0008)).to eq(["editable"])
      expect(described_class.restrictions(0x0200)).to eq(["bitmap-only"])
      expect(described_class.restrictions(0x0002 | 0x0100))
        .to eq(["restricted-license", "no-subsetting"])
      expect(described_class.restrictions(0x0004 | 0x0008))
        .to eq(["preview-print", "editable"])
    end
  end

  describe "formula and style models" do
    let(:formula) do
      Fontist::Formula.from_yaml(<<~YAML)
        schema_version: 5
        name: Restricted Trial
        restrictions:
        - trial
        - no-commercial-use
        resources:
          trial.zip:
            urls: ["https://example.com/trial.zip"]
        fonts:
        - name: Trial Font
          styles:
          - family_name: Trial Font
            type: Regular
            font: TrialFont.ttf
            embedding:
            - restricted-license
            - no-subsetting
      YAML
    end

    it "reads formula restrictions" do
      expect(formula.restricted?).to be true
      expect(formula.restriction_label).to eq("trial, no-commercial-use")
      expect(formula.restrictions).to eq(["trial", "no-commercial-use"])
    end

    it "reads style embedding restrictions" do
      style = formula.all_fonts.first.styles.first

      expect(style.embedding).to eq(["restricted-license", "no-subsetting"])
    end

    it "treats a formula with no restrictions as unrestricted" do
      open_formula = Fontist::Formula.from_yaml(<<~YAML)
        schema_version: 5
        name: Open
        resources:
          open.zip:
            urls: ["https://example.com/open.zip"]
      YAML

      expect(open_formula.restricted?).to be false
      expect(open_formula.restriction_label).to be_nil
    end
  end

  describe "FormulaPicker restricted preference" do
    def formula_yaml(name:, version:, restrictions: nil, size: 100)
      restriction_block = restrictions ? "restrictions: [#{restrictions}]\n" : ""
      <<~YAML
        schema_version: 5
        name: #{name}
        #{restriction_block}resources:
          #{name.downcase.tr(' ', '_')}.zip:
            urls: ["https://example.com/#{name.downcase.tr(' ', '_')}.zip"]
            file_size: #{size}
        fonts:
        - name: Test Restricted
          styles:
          - family_name: Test Restricted
            type: Regular
            version: "#{version}"
            font: TestRestricted.ttf
      YAML
    end

    let(:unrestricted) do
      Fontist::Formula.from_yaml(
        formula_yaml(name: "Free Version", version: "1.0", size: 200),
      )
    end
    let(:restricted) do
      Fontist::Formula.from_yaml(
        formula_yaml(name: "Trial Version", version: "2.0",
                     restrictions: "trial", size: 100),
      )
    end

    def pick(**options)
      Fontist::FormulaPicker.new("Test Restricted", **options)
        .call([unrestricted, restricted])
    end

    it "prefers the unrestricted formula over a newer restricted one" do
      expect(pick).to eq([unrestricted])
    end

    it "allows the newest restricted formula with allow_restricted" do
      expect(pick(allow_restricted: true)).to eq([restricted])
    end

    it "allows a restricted version named explicitly" do
      expect(pick(version: "2.0")).to eq([restricted])
    end

    it "uses a restricted formula when no unrestricted one exists" do
      chosen = Fontist::FormulaPicker.new("Test Restricted")
        .call([restricted])

      expect(chosen).to eq([restricted])
    end
  end

  describe "import metadata" do
    it "records restricted-license embedding from OS/2 fsType 2" do
      path = File.join(__dir__, "../examples/fonts/NISC18030.ttf")
      metadata = Fontist::Import::FontMetadataExtractor.new(path).extract

      expect(metadata.embedding).to eq(["restricted-license"])
      expect(Fontist::Import::Otf::FontFile.new(path).to_style[:embedding])
        .to eq(["restricted-license"])
    end

    it "records editable and preview-print embedding for fsType 12" do
      path = File.join(__dir__, "../examples/fonts/texgyrechorus-mediumitalic.otf")
      metadata = Fontist::Import::FontMetadataExtractor.new(path).extract

      expect(metadata.embedding).to eq(["preview-print", "editable"])
    end

    it "leaves installable fonts without embedding restrictions" do
      path = File.join(__dir__, "../examples/fonts/DejaVuSerif.ttf")
      metadata = Fontist::Import::FontMetadataExtractor.new(path).extract

      expect(metadata.embedding).to be_nil.or eq([])
      expect(Fontist::Import::Otf::FontFile.new(path).to_style)
        .not_to have_key(:embedding)
    end

    it "records collection member embedding restrictions" do
      path = File.join(__dir__, "../examples/fonts/CAMBRIA.TTC")
      collection = Fontist::Import::Files::CollectionFile.from_path(path)

      expect(collection.fonts.first.to_style[:embedding]).to eq(["editable"])
    end
  end

  describe "CLI list details" do
    include_context "fresh home"

    before do
      allow(Fontist.ui).to receive(:say).and_call_original
      allow(Fontist.ui).to receive(:success).and_call_original
      allow(Fontist.ui).to receive(:error).and_call_original
      path = Fontist.formulas_path.join("trial_font.yml")
      FileUtils.mkdir_p(path.dirname)
      File.write(path, <<~YAML)
        schema_version: 5
        name: Trial Font
        restrictions: [trial]
        resources:
          trial.zip:
            urls: ["https://example.com/trial.zip"]
        fonts:
        - name: Trial Font
          styles:
          - family_name: Trial Font
            type: Regular
            font: TrialFont.ttf
            embedding: [restricted-license]
      YAML
      Fontist::Index.rebuild
    end

    it "shows formula restrictions and style embedding" do
      out = StringIO.new
      err = StringIO.new
      previous_out = $stdout
      previous_err = $stderr
      $stdout = out
      $stderr = err
      status = Fontist::CLI.start(["list", "Trial Font", "--details"],
                                  exit_on_failure: false)
      $stdout = previous_out
      $stderr = previous_err

      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(out.string).to include("Restrictions: trial")
      expect(err.string).to include("embedding: restricted-license")
    end
  end
end
