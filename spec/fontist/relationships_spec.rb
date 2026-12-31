require "spec_helper"

RSpec.describe "font relationships" do
  let(:urw_yaml) do
    <<~YAML
      ---
      schema_version: 5
      name: URW Sample
      open_license: OFL 1.1
      spdx_license: OFL-1.1-RFN
      resources:
        urw.zip:
          urls: ["https://example.com/urw.zip"]
      fonts:
      - name: D050000L
        relationships:
          substitutes_for:
          - ITC Zapf Dingbats
          - Zapf Dingbats
        styles:
        - family_name: D050000L
          type: Regular
          font: D050000L.ttf
    YAML
  end

  let(:liberation_yaml) do
    <<~YAML
      ---
      schema_version: 5
      name: Liberation Sample
      open_license: OFL 1.1
      resources:
        liberation.zip:
          urls: ["https://example.com/liberation.zip"]
      fonts:
      - name: Liberation Serif
        relationships:
          compatible_with:
          - Times New Roman
          style_of: Times
        styles:
        - family_name: Liberation Serif
          type: Regular
          font: LiberationSerif-Regular.ttf
    YAML
  end

  let(:urw_formula) { Fontist::Formula.from_yaml(urw_yaml) }
  let(:liberation_formula) { Fontist::Formula.from_yaml(liberation_yaml) }

  describe "formula model" do
    it "parses relationships on a font" do
      entry = urw_formula.font_relationships.first

      expect(entry[:family]).to eq("D050000L")
      expect(entry[:relationships].substitutes_for)
        .to eq(["ITC Zapf Dingbats", "Zapf Dingbats"])
      expect(entry[:relationships].target_families)
        .to eq(["ITC Zapf Dingbats", "Zapf Dingbats"])
      expect(urw_formula.all_fonts.first.relationships.substitutes_for)
        .to eq(["ITC Zapf Dingbats", "Zapf Dingbats"])
    end

    it "includes compatible_with and style_of as substitution targets" do
      rel = liberation_formula.font_relationships.first[:relationships]

      expect(rel.compatible_with).to eq(["Times New Roman"])
      expect(rel.style_of).to eq("Times")
      expect(rel.target_families)
        .to eq(["Times New Roman", "Times"])
    end
  end

  describe "Fontist::Relationships" do
    include_context "fresh home"

    before do
      write_formula("urw_sample.yml", urw_yaml)
      write_formula("liberation_sample.yml", liberation_yaml)
      Fontist::Index.rebuild
    end

    def write_formula(relative, content)
      path = Fontist.formulas_path.join(relative)
      FileUtils.mkdir_p(path.dirname)
      File.write(path, content)
    end

    it "returns the relationships declared for a family" do
      declared = Fontist::Relationships.declared("D050000L")

      expect(declared.substitutes_for)
        .to eq(["ITC Zapf Dingbats", "Zapf Dingbats"])
    end

    it "finds the fonts that can substitute for a family" do
      matches = Fontist::Relationships.substitutes("Zapf Dingbats")

      expect(matches.map { |m| [m.family, m.formula] })
        .to eq([["D050000L", "urw_sample"]])
      expect(matches.first.license_label).to eq("open (OFL-1.1-RFN)")
    end

    it "resolves compatible_with and style_of targets" do
      families = Fontist::Relationships.substitutes("Times")
        .map(&:family)

      expect(families).to eq(["Liberation Serif"])
    end
  end

  describe "Fontconfig aliases" do
    it "generates accept aliases from the declared relationships" do
      rules = Fontist::Fontconfig.alias_rules([urw_formula, liberation_formula])

      expect(rules.length).to eq(4)
      expect(rules.join("\n")).to include(
        "<family>Zapf Dingbats</family>\n  <accept>\n    " \
        "<family>D050000L</family>",
      )
      expect(rules.join("\n")).to include("<family>Times New Roman</family>")
    end

    it "deduplicates pairs and skips self substitution" do
      self_ref = Fontist::Formula.from_yaml(<<~YAML)
        schema_version: 5
        name: Self
        resources:
          self.zip:
            urls: ["https://example.com/self.zip"]
        fonts:
        - name: Same
          relationships:
            substitutes_for: [Same, Same]
          styles:
          - family_name: Same
            type: Regular
            font: Same.ttf
      YAML

      expect(Fontist::Fontconfig.alias_pairs([self_ref])).to eq([])
    end

    include_context "fresh home"

    around do |example|
      Dir.mktmpdir do |dir|
        ENV["XDG_CONFIG_HOME"] = @xdg_config_home = dir
        example.run
        ENV["XDG_CONFIG_HOME"] = @xdg_config_home = nil
      end
    end

    let(:config_path) do
      File.join(@xdg_config_home, "fontconfig", "conf.d", "10-fontist.conf")
    end

    before do
      allow(Fontist::Helpers).to receive(:run).and_return("")
      path = Fontist.formulas_path.join("urw_sample.yml")
      FileUtils.mkdir_p(path.dirname)
      File.write(path, urw_yaml)
      target = Fontist.fonts_path.join("urw_sample")
      FileUtils.mkdir_p(target)
      example_font_to("Lato-Heavy.ttf", target)
      Fontist::Indexes::FontistIndex.instance.rebuild
    end

    it "writes substitution aliases for installed formulas and refreshes them" do
      FileUtils.mkdir_p(File.dirname(config_path))
      File.write(config_path, "stale")

      Fontist::Fontconfig.new.update

      content = File.read(config_path)
      expect(content).to include("<family>Zapf Dingbats</family>")
      expect(content).to include("<family>D050000L</family>")
      expect(content).not_to include("stale")
    end
  end

  describe "CLI" do
    include_context "fresh home"

    before do
      allow(Fontist.ui).to receive(:say).and_call_original
      path = Fontist.formulas_path.join("urw_sample.yml")
      FileUtils.mkdir_p(path.dirname)
      File.write(path, urw_yaml)
      Fontist::Index.rebuild
    end

    def run_cli(*args)
      out = StringIO.new
      previous = $stdout
      $stdout = out
      status = Fontist::CLI.start(args, exit_on_failure: false)
      [status, out.string]
    ensure
      $stdout = previous
    end

    it "prints declared and reverse relationships" do
      status, output = run_cli("relationships", "D050000L")
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(output).to include("Substitutes for: ITC Zapf Dingbats, Zapf Dingbats")

      status, output = run_cli("relationships", "Zapf Dingbats")
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(output).to include("Fonts that can substitute for 'Zapf Dingbats':")
      expect(output).to include("D050000L [urw_sample; open (OFL-1.1-RFN)]")

      status, output = run_cli("relationships", "Zapf Dingbats", "--json")
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      payload = JSON.parse(output)
      expect(payload["substitutes"].first["family"]).to eq("D050000L")
    end
  end
end
