require "spec_helper"
require "omnizip"

RSpec.describe "Fontist::Import::CreateFormula TTC support" do
  let(:ttc_path) do
    File.expand_path("../../examples/fonts/Times.ttc", __dir__)
  end

  around do |example|
    Dir.mktmpdir do |tmp|
      Dir.chdir(tmp) { example.run }
    end
  end

  def create_formula(source)
    path = Fontist::Import::CreateFormula.new(
      source, schema_version: 5
    ).call
    [path, YAML.load_file(path)]
  end

  it "creates a font_collections formula from a direct TTC file" do
    _path, formula = create_formula(ttc_path)

    expect(formula["fonts"]).to be_nil
    collection = formula["font_collections"].first
    expect(collection["filename"]).to eq("Times.ttc")
    styles = collection["fonts"].flat_map { |font| font["styles"] }
    expect(styles.map { |style| style["type"] })
      .to contain_exactly("Bold", "Bold Italic", "Italic", "Regular")

    resource = formula["resources"].values.first
    expect(resource["format"]).to eq("ttc")
  end

  it "creates a font_collections formula from a TTC inside an archive" do
    archive = File.join(Dir.pwd, "times.zip")
    Omnizip::Archive.create(archive) do |a|
      a.add_file(ttc_path, "Times.ttc")
    end

    _path, formula = create_formula(archive)

    expect(formula["font_collections"].first["filename"]).to eq("Times.ttc")
    resource = formula["resources"].values.first
    expect(resource["format"]).to eq("ttc")
  end
end
