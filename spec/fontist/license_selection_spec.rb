require "spec_helper"

RSpec.describe "license selection" do
  let(:open_formula_yaml) do
    <<~YAML
      ---
      schema_version: 5
      name: Open Serif
      spdx_license: OFL-1.1-RFN
      open_license: SIL Open Font License 1.1
      resources:
        open_serif.zip:
          urls: ["https://example.com/open_serif.zip"]
          file_size: 100
      fonts:
      - name: Test Serif
        styles:
        - family_name: Test Serif
          type: Regular
          version: "1.0"
          font: TestSerif-Regular.ttf
    YAML
  end

  let(:proprietary_formula_yaml) do
    <<~YAML
      ---
      schema_version: 5
      name: Proprietary Serif
      requires_license_agreement: Proprietary EULA text
      resources:
        proprietary_serif.zip:
          urls: ["https://example.com/proprietary_serif.zip"]
          file_size: 50
      fonts:
      - name: Test Serif
        styles:
        - family_name: Test Serif
          type: Regular
          version: "1.0"
          font: TestSerif-Regular.ttf
    YAML
  end

  let(:open_formula) { Fontist::Formula.from_yaml(open_formula_yaml) }
  let(:proprietary_formula) do
    Fontist::Formula.from_yaml(proprietary_formula_yaml)
  end

  describe "Formula license helpers" do
    it "classifies open and proprietary formulas" do
      expect(open_formula.license_type).to eq(:open)
      expect(open_formula.license_label).to eq("open (OFL-1.1-RFN)")
      expect(proprietary_formula.license_type).to eq(:proprietary)
      expect(proprietary_formula.license_label).to eq("proprietary")
    end

    it "matches selectors case-insensitively, by class and by SPDX id" do
      expect(open_formula.matches_license?("open")).to be true
      expect(open_formula.matches_license?("proprietary")).to be false
      expect(open_formula.matches_license?("OFL-1.1")).to be true
      expect(open_formula.matches_license?("ofl-1.1-rfn")).to be true
      expect(open_formula.matches_license?("MIT")).to be false
      expect(proprietary_formula.matches_license?("proprietary")).to be true
      expect(proprietary_formula.matches_license?("restricted")).to be true
      expect(proprietary_formula.matches_license?("open")).to be false
    end
  end

  describe "FormulaPicker license filter" do
    let(:formulas) { [proprietary_formula, open_formula] }

    def pick(license)
      Fontist::FormulaPicker.new("Test Serif", license: license).call(formulas)
    end

    it "keeps only formulas matching the requested license class" do
      expect(pick("open")).to eq([open_formula])
      expect(pick("proprietary")).to eq([proprietary_formula])
    end

    it "matches an SPDX identifier without its RFN suffix" do
      expect(pick("OFL-1.1")).to eq([open_formula])
    end

    it "raises a clear error listing the available formulas" do
      expect { pick("MIT") }
        .to raise_error(Fontist::Errors::LicenseNotAvailableError) do |error|
        expect(error.message).to include("No formula for 'Test Serif' matches license 'MIT'")
        expect(error.message).to include("open (OFL-1.1-RFN)")
        expect(error.message).to include("proprietary")
      end
    end

    it "does not filter when no license is requested" do
      chosen = Fontist::FormulaPicker.new("Test Serif").call(formulas)
      expect(chosen).to eq([proprietary_formula]) # smallest file size
    end
  end

  describe "FormulaChoice" do
    it "returns the formula picked by the user" do
      allow(Fontist.ui).to receive(:ask).and_return("2")

      chosen = Fontist::FormulaChoice.new(
        "Test Serif", [proprietary_formula, open_formula]
      ).call

      expect(chosen).to eq(open_formula)
    end

    it "returns the first formula for an empty answer" do
      allow(Fontist.ui).to receive(:ask).and_return("")

      chosen = Fontist::FormulaChoice.new(
        "Test Serif", [proprietary_formula, open_formula]
      ).call

      expect(chosen).to eq(proprietary_formula)
    end

    it "returns nil for an invalid answer" do
      allow(Fontist.ui).to receive(:ask).and_return("99")

      chosen = Fontist::FormulaChoice.new(
        "Test Serif", [proprietary_formula, open_formula]
      ).call

      expect(chosen).to be_nil
    end
  end

  describe "CLI" do
    include_context "fresh home"

    before do
      allow(Fontist.ui).to receive(:say).and_call_original
      write_formula("open_serif.yml", open_formula_yaml)
      write_formula("proprietary_serif.yml", proprietary_formula_yaml)
      Fontist::Index.rebuild
    end

    def write_formula(relative, content)
      path = Fontist.formulas_path.join(relative)
      FileUtils.mkdir_p(path.dirname)
      File.write(path, content)
    end

    def run_cli(args)
      out = StringIO.new
      previous = $stdout
      $stdout = out
      status = Fontist::CLI.start(args, exit_on_failure: false)
      [status, out.string]
    ensure
      $stdout = previous
    end

    it "filters list by license and shows license details" do
      status, output = run_cli(["list", "Test Serif", "--details"])
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(output).to include("License: open (OFL-1.1-RFN)")
      expect(output).to include("License: proprietary")
      expect(output).to include("Size: 100 B")

      status, output = run_cli(["list", "Test Serif", "--license", "open"])
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(output).to include("open_serif")
      expect(output).not_to include("proprietary_serif")

      status, _ = run_cli(["list", "Test Serif", "--license", "MIT"])
      expect(status).to eq(Fontist::CLI::STATUS_FORMULA_NOT_FOUND)
    end

    it "install --license rejects a font with no matching license" do
      status, _ = run_cli(["install", "Test Serif", "--license", "MIT"])
      expect(status).to eq(Fontist::CLI::STATUS_FORMULA_NOT_FOUND)
    end
  end
end
