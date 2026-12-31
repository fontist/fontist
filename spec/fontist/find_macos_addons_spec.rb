require "spec_helper"
require "fontist/font_finder"
require "fontist/format_spec"

RSpec.describe "fontist find --macos-addons" do
  include_context "fresh home"

  let(:font7_formula) do
    <<~YAML
      schema_version: 5
      name: Canela
      platforms: [macos-font7]
      import_source:
        type: macos
        framework_version: 7
        posted_date: '2024-01-01T00:00:00Z'
        asset_id: abc123
      resources:
        canela.zip:
          urls: ["https://example.com/canela.zip"]
          format: ttf
      fonts:
      - name: Canela
        styles:
        - family_name: Canela
          type: Regular
          font: Canela.ttf
    YAML
  end

  let(:font8_formula) do
    <<~YAML
      schema_version: 5
      name: Mukta
      platforms: [macos-font8]
      import_source:
        type: macos
        framework_version: 8
        posted_date: '2025-08-05T18:58:57Z'
        asset_id: 10m11177
      resources:
        mukta.zip:
          urls: ["https://example.com/mukta.zip"]
          format: ttc
      font_collections:
      - filename: Mukta.ttc
        fonts:
        - name: Mukta
          styles:
          - family_name: Mukta
            type: Regular
            font: Mukta.ttc
        - name: Mukta Malar Bold
          styles:
          - family_name: Mukta Malar Bold
            type: Regular
            font: Mukta.ttc
    YAML
  end

  let(:google_formula) do
    <<~YAML
      schema_version: 5
      name: Roboto
      resources:
        ttf_static:
          source: google
          family: Roboto
          files: ["https://fonts.gstatic.com/roboto.ttf"]
          format: ttf
      fonts:
      - name: Roboto
        styles:
        - family_name: Roboto
          type: Regular
          font: roboto.ttf
    YAML
  end

  before do
    # Specs globally mute Fontist.ui.say; restore the real output so the
    # CLI's printed listing is observable.
    allow(Fontist.ui).to receive(:say).and_call_original
    write_formula("macos/font7/canela.yml", font7_formula)
    write_formula("macos/font8/mukta_10m11177.yml", font8_formula)
    write_formula("google/roboto.yml", google_formula)
  end

  def write_formula(relative, content)
    path = Fontist.formulas_path.join(relative)
    FileUtils.mkdir_p(path.dirname)
    File.write(path, content)
  end

  def run_find(*args)
    out = StringIO.new
    previous = $stdout
    $stdout = out
    status = Fontist::CLI.start(["find", *args])
    [status, out.string]
  ensure
    $stdout = previous
  end

  it "lists all macOS add-on families, not other formulas" do
    matches = Fontist::FontFinder.new.macos_addons

    expect(matches.map(&:name)).to contain_exactly("Canela", "Mukta",
                                                   "Mukta Malar Bold")
    expect(matches.find { |m| m.name == "Canela" }.formula)
      .to eq("macos/font7/canela")
    expect(matches.find { |m| m.name == "Mukta" }.catalog).to eq(8)
    expect(matches.find { |m| m.name == "Mukta" }.format).to eq("ttc")
  end

  it "filters by catalog version" do
    matches = Fontist::FontFinder.new(catalog: 7).macos_addons

    expect(matches.map(&:name)).to eq(["Canela"])
  end

  it "filters by family substring" do
    matches = Fontist::FontFinder.new(family: "mukt").macos_addons

    expect(matches.map(&:name)).to contain_exactly("Mukta", "Mukta Malar Bold")
  end

  it "filters by format" do
    spec = Fontist::FormatSpec.new(format: "ttf")
    matches = Fontist::FontFinder.new(format_spec: spec).macos_addons

    expect(matches.map(&:name)).to eq(["Canela"])
  end

  it "prints details and JSON through the CLI" do
    status, output = run_find("--macos-addons", "--catalog", "7")
    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
    expect(output).to include("Canela")
    expect(output).to include("Formula: macos/font7/canela")
    expect(output).to include("Catalog: Font7 framework")

    status, output = run_find("--macos-addons", "--family", "mukt", "--json")
    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
    entries = JSON.parse(output)
    expect(entries.map { |e| [e["name"], e["catalog"], e["formula"]] })
      .to contain_exactly(
        ["Mukta", 8, "macos/font8/mukta_10m11177"],
        ["Mukta Malar Bold", 8, "macos/font8/mukta_10m11177"],
      )
  end
end
