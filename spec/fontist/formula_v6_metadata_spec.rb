require "spec_helper"
require "tmpdir"

RSpec.describe "Formula v6 metadata" do
  let(:v6_yaml) do
    File.read("spec/examples/formulas/v6_example.yml")
  end
  let(:formula) { Fontist::Formula.from_yaml(v6_yaml) }

  def v6_style(formula = self.formula)
    formula.all_fonts.first.styles.first
  end

  describe "parsing and preservation" do
    it "parses the schema v6 fields on FontStyle" do
      expect(formula.schema_version).to eq(6)
      expect(formula.v6?).to be true
      expect(formula.v5?).to be true
      expect(formula.v5_compatible?).to be true
      expect(formula.effective_schema_version).to eq(6)

      style = v6_style
      expect(style.unicode.total_codepoints).to eq(191)
      expect(style.unicode.ranges).to eq(["U+0020-007E", "U+00A0-00FF"])
      expect(style.unicode.blocks).to eq(["Basic Latin", "Latin-1 Supplement"])
      expect(style.unicode.scripts).to eq(["Latin"])
      expect(style.opentype_features).to eq(["calt", "kern", "liga"])
      expect(style.color_formats).to eq(["colr_v1", "cpal"])
      expect(style.axes.map(&:tag)).to eq(["wght", "opsz"])
      expect(style.axes.first.name).to eq("Weight")
      expect(style.axes.first.min).to eq(100.0)
      expect(style.axes.first.default).to eq(400.0)
      expect(style.axes.first.max).to eq(900.0)
      expect(style.named_instances.map(&:name)).to eq(["Regular", "Bold"])
      expect(style.named_instances.first.postscript_name)
        .to eq("V6Example-Regular")
      expect(style.named_instances.first.coordinates)
        .to eq("wght" => 400, "opsz" => 14)
      expect(style.fs_type).to eq(8)
      expect(style.embedding).to eq(["editable"])
      expect(style.v6_metadata?).to be true
    end

    it "round-trips v6 metadata through serialization" do
      redumped = Fontist::Formula.from_yaml(formula.to_yaml)

      expect(redumped).to eq(formula)
      expect(redumped.metadata.to_hash).to eq(formula.metadata.to_hash)
      expect(v6_style(redumped).axes.first.default).to eq(400.0)
      expect(v6_style(redumped).named_instances.last.coordinates)
        .to eq("wght" => 700, "opsz" => 14)
    end

    it "keeps v5 and v4 formulas compatible with empty metadata" do
      v5 = Fontist::Formula.from_yaml(<<~YAML)
        schema_version: 5
        name: Legacy V5
        resources:
          legacy.zip:
            urls: [https://example.invalid/legacy.zip]
            format: ttf
        fonts:
        - name: Legacy V5
          styles:
          - family_name: Legacy V5
            type: Regular
            font: LegacyV5-Regular.ttf
            formats: [ttf]
      YAML
      expect(v5.v5?).to be true
      expect(v5.v6?).to be false
      expect(v5.effective_schema_version).to eq(5)
      expect(v5.metadata.has_metadata).to be false
      expect(v5.metadata.styles).to eq([])

      v4 = Fontist::Formula.from_yaml(<<~YAML)
        name: Legacy V4
        resources:
          legacy.zip:
            urls: [https://example.invalid/legacy.zip]
        fonts:
        - name: Legacy V4
          styles:
          - family_name: Legacy V4
            type: Regular
            font: LegacyV4-Regular.ttf
      YAML
      expect(v4.v5?).to be false
      expect(v4.v6?).to be false
      expect(v4.effective_schema_version).to eq(4)
      expect(v4.metadata.has_metadata).to be false
    end
  end

  describe "v5-compatible selection" do
    include_context "fresh home"

    it "selects resources by format on a v6 formula" do
      formula = Fontist::Formula.from_yaml(<<~YAML)
        schema_version: 6
        name: V6 Select
        resources:
          ttf_static:
            source: google
            family: V6 Select
            urls: [https://example.invalid/v6.ttf]
            format: ttf
          woff2_static:
            source: google
            family: V6 Select
            urls: [https://example.invalid/v6.woff2]
            format: woff2
        fonts:
        - name: V6 Select
          styles:
          - family_name: V6 Select
            type: Regular
            font: V6Select-Regular.ttf
            formats: [ttf]
            unicode:
              total_codepoints: 1
              ranges: [U+0041]
      YAML
      spec = Fontist::FormatSpec.new(format: "woff2")
      chosen = Fontist::FormulaPicker.new("V6 Select", format_spec: spec)
        .call([formula])

      expect(chosen).to be_a(Array)
      expect(chosen.first.resources.map(&:format)).to eq(["woff2"])
    end

    it "includes v6 formulas in capability searches" do
      File.write(Fontist.formulas_path.join("v6_finder.yml"), <<~YAML)
        schema_version: 6
        name: V6 Finder
        resources:
          v6_static:
            source: google
            family: V6 Finder
            urls: [https://example.invalid/v6.ttf]
            format: ttf
        fonts:
        - name: V6 Finder
          styles:
          - family_name: V6 Finder
            type: Regular
            font: V6Finder-Regular.ttf
            formats: [ttf]
            unicode:
              total_codepoints: 1
              ranges: [U+0041]
            opentype_features: [kern]
      YAML
      Fontist::Index.rebuild
      matches = Fontist::FontFinder.new.by_format("ttf")

      expect(matches.map(&:name)).to eq(["V6 Finder"])
      expect(matches.first.metadata).to be_a(Fontist::FormulaMetadata)
      expect(matches.first.to_h[:metadata]["styles"].first["opentype_features"])
        .to eq(["kern"])
    end
  end

  describe "#metadata" do
    it "projects the catalog metadata with collection substitution" do
      metadata = formula.metadata

      expect(metadata).to be_a(Fontist::FormulaMetadata)
      expect(metadata.schema_version).to eq(6)
      expect(metadata.v5_compatible).to be true
      expect(metadata.has_metadata).to be true
      expect(metadata.styles.size).to eq(2)

      hash = metadata.to_hash
      expect(hash).to eq(
        "schema_version" => 6,
        "v5_compatible" => true,
        "has_metadata" => true,
        "styles" => [
          {
            "family_name" => "V6 Example",
            "type" => "Regular",
            "font" => "V6Example-Regular.ttf",
            "formats" => ["ttf"],
            "variable_font" => true,
            "variable_axes" => ["wght", "opsz"],
            "weight" => 400,
            "unicode" => {
              "total_codepoints" => 191,
              "ranges" => ["U+0020-007E", "U+00A0-00FF"],
              "blocks" => ["Basic Latin", "Latin-1 Supplement"],
              "scripts" => ["Latin"],
            },
            "opentype_features" => ["calt", "kern", "liga"],
            "color_formats" => ["colr_v1", "cpal"],
            "axes" => [
              { "tag" => "wght", "name" => "Weight", "min" => 100.0,
                "default" => 400.0, "max" => 900.0 },
              { "tag" => "opsz", "name" => "Optical Size", "min" => 8.0,
                "default" => 14.0, "max" => 144.0 },
            ],
            "named_instances" => [
              { "name" => "Regular",
                "postscript_name" => "V6Example-Regular",
                "coordinates" => { "wght" => 400, "opsz" => 14 } },
              { "name" => "Bold", "postscript_name" => "V6Example-Bold",
                "coordinates" => { "wght" => 700, "opsz" => 14 } },
            ],
            "fs_type" => 8,
            "embedding" => ["editable"],
          },
          {
            "family_name" => "V6 Example Collection",
            "type" => "Regular",
            "font" => "V6Example.ttc",
            "unicode" => {
              "total_codepoints" => 2,
              "ranges" => ["U+0041-0042"],
            },
            "color_formats" => ["svg"],
            "fs_type" => 0,
          },
        ],
      )
    end
  end

  describe "catalog API" do
    include_context "fresh home"

    it "lists metadata-bearing formulas by key" do
      example_formula("v6_example.yml")

      catalog = Fontist::Formula.metadata_catalog
      expect(catalog.map { |entry| entry[:key] }).to include("v6_example")
      entry = catalog.find { |item| item[:key] == "v6_example" }
      expect(entry[:metadata]).to be_a(Fontist::FormulaMetadata)
      expect(entry[:metadata].has_metadata).to be true
    end

    it "projects metadata over the conformance formulas corpus" do
      paths = Dir["spec/fixtures/conformance/formulas/*.yml"]
      expect(paths).not_to be_empty
      paths.each do |path|
        formula = Fontist::Formula.from_file(path)
        expect(formula).not_to be_nil, path
        metadata = formula.metadata
        expect(metadata).to be_a(Fontist::FormulaMetadata)
        expect(metadata.v5_compatible).to eq(formula.v5?)
        expect(metadata.has_metadata).to eq(metadata.styles.any?)
      end
    end
  end

  describe "importer emission" do
    let(:work_sans) do
      File.join(__dir__, "..", "examples", "fonts", "WorkSans-VF.ttf")
    end
    let(:dejavu) do
      File.join(__dir__, "..", "examples", "fonts", "DejaVuSerif.ttf")
    end
    let(:andale) do
      File.join(__dir__, "..", "examples", "fonts", "Andale Mono.ttf")
    end

    it "extracts unicode, features, axes and instances of a variable font" do
      metadata = Fontist::Import::FontMetadataExtractor.new(work_sans).extract

      expect(metadata.unicode.total_codepoints).to be > 100
      expect(metadata.unicode.ranges.first(2)).to eq(["U+0000", "U+000D"])
      expect(metadata.opentype_features).to include("kern", "liga")
      expect(metadata.opentype_features)
        .to eq(metadata.opentype_features.uniq.sort)
      expect(metadata.axes.map(&:tag)).to eq(["wght"])
      expect(metadata.axes.first.name).to eq("Weight")
      expect(metadata.axes.first.min).to eq(100.0)
      expect(metadata.axes.first.default).to eq(400.0)
      expect(metadata.axes.first.max).to eq(900.0)
      expect(metadata.named_instances.first.name).to eq("Thin")
      expect(metadata.named_instances.first.coordinates).to eq("wght" => 100.0)
      expect(metadata.fs_type).to eq(0)
      expect(metadata.embedding).to be_nil
    end

    it "extracts cmap coverage and OpenType features from a static font" do
      metadata = Fontist::Import::FontMetadataExtractor.new(dejavu).extract

      expect(metadata.unicode.total_codepoints).to be > 1000
      expect(metadata.unicode.ranges).to include("U+0020-007E")
      expect(metadata.opentype_features).to include("kern", "liga")
      expect(metadata.axes).to be_nil
      expect(metadata.named_instances).to be_nil
    end

    it "records fsType and embedding alongside the v6 metadata" do
      metadata = Fontist::Import::FontMetadataExtractor.new(andale).extract

      expect(metadata.fs_type).to eq(8)
      expect(metadata.embedding).to eq(["editable"])
      style = Fontist::Import::Otf::FontFile.new(andale).to_style
      expect(style[:fs_type]).to eq(8)
      expect(style[:unicode].ranges).to include("U+0020-007E")
    end

    it "emits v6 style metadata for schema_version 6 and omits it for 5" do
      Dir.mktmpdir do |tmp|
        Dir.chdir(tmp) do
          v6_path = Fontist::Import::CreateFormula.new(
            work_sans, schema_version: 6
          ).call
          v6 = YAML.load_file(v6_path)
          style = v6["fonts"].first["styles"].first
          expect(v6["schema_version"]).to eq(6)
          expect(style["unicode"]["ranges"]).not_to be_empty
          expect(style["opentype_features"]).to include("kern")
          expect(style["axes"].first["tag"]).to eq("wght")
          expect(style["named_instances"].first["name"]).to eq("Thin")
          expect(style["fs_type"]).to eq(0)
          resource = v6["resources"].values.first
          expect(resource["variable_axes"]).to eq(["wght"])

          v5_path = Fontist::Import::CreateFormula.new(
            work_sans, schema_version: 5
          ).call
          v5_style = YAML.load_file(v5_path)["fonts"].first["styles"].first
          expect(v5_style.keys).not_to include(
            "unicode", "opentype_features", "color_formats", "axes",
            "named_instances", "fs_type"
          )
        end
      end
    end
  end

  describe "manifest response metadata" do
    include_context "fresh home"

    it "carries v6 metadata on matching manifest styles" do
      no_fonts do
        FileUtils.mkdir_p(Fontist.formulas_path)
        File.write(Fontist.formulas_path.join("andale_v6.yml"), <<~YAML)
          schema_version: 6
          name: Andale Mono
          resources:
            andale:
              urls: [https://example.invalid/andale.zip]
          fonts:
          - name: Andale Mono
            styles:
            - family_name: Andale Mono
              type: Regular
              full_name: Andale Mono
              post_script_name: AndaleMono
              font: AndaleMo.TTF
              formats: [ttf]
              weight: 400
              variable_font: true
              variable_axes: [wght]
              unicode:
                total_codepoints: 654
                ranges: [U+0020-007E]
              opentype_features: [kern]
              fs_type: 8
              embedding: [editable]
        YAML
        Fontist::Index.rebuild
        example_font_to_fontist("AndaleMo.TTF")
        Fontist::Indexes::FontistIndex.instance.reset_cache
        Fontist::SystemFont.reset_find_styles_cache

        manifest = Fontist::Manifest.from_yaml("Andale Mono:\n- Regular")
        response = manifest.to_response

        expect(response).to be_a(Fontist::ManifestResponse)
        style = response.fonts.first.styles.first
        expect(style.fs_type).to eq(8)
        expect(style.variable_font).to be true
        expect(style.unicode.total_codepoints).to eq(654)
        expect(style.opentype_features).to eq(["kern"])
        expect(response.to_hash["Andale Mono"]["Regular"]).to include(
          "variable_font" => true,
          "variable_axes" => ["wght"],
          "fs_type" => 8,
          "unicode" => {
            "total_codepoints" => 654,
            "ranges" => ["U+0020-007E"],
          },
          "opentype_features" => ["kern"],
          "embedding" => ["editable"],
        )
      end
    end
  end
end
