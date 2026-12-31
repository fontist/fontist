require "spec_helper"
require "omnizip"

RSpec.describe Fontist::Import::LomtImporter do
  let(:home) { "https://www.theleagueofmoveabletype.com" }
  let(:page_url) { "#{home}/league-gothic" }
  let(:archive_url) do
    "https://github.com/theleagueof/league-gothic/releases/download/1.601/LeagueGothic-1.601.zip"
  end
  let(:license_url) do
    "https://github.com/theleagueof/league-gothic/blob/master/OFL.txt"
  end
  let(:font_file) do
    File.expand_path("../../examples/fonts/DejaVuSerif.ttf", __dir__)
  end

  def build_zip(path, with_license:)
    Omnizip::Archive.create(path) do |archive|
      archive.add_file(font_file, "DejaVuSerif.ttf")
      if with_license
        archive.add_data("OFL.txt", "SIL Open Font License, Version 1.1")
      end
    end
    path
  end

  it "imports formulas from the catalogue pages" do
    Dir.mktmpdir do |dir|
      zip = build_zip(File.join(dir, "ler.zip"), with_license: true)
      output = File.join(dir, "formulas")
      cache = File.join(dir, "cache")

      stub_request(:get, "#{home}/").to_return(
        status: 200,
        body: '<a href="league-gothic">League Gothic</a> ' \
              '<a href="raleway">Raleway</a> ' \
              '<a href="https://github.com/theleagueof">GitHub</a> ' \
              '<a href="/manifesto">Manifesto</a>',
      )
      stub_request(:get, page_url).to_return(
        status: 200,
        body: %(<a href="#{archive_url}">Download</a> ) +
              %(<a href="#{license_url}">OFL</a>),
      )
      stub_request(:get, archive_url).to_return(
        status: 200, body: File.binread(zip)
      )

      result = described_class.new(
        output_path: output, font_name: "league",
        import_cache: cache, schema_version: 5,
      ).call

      expect(result[:successful]).to eq(1)
      expect(result[:failed]).to eq(0)
      formulas = Dir[File.join(output, "*.yml")]
      expect(formulas.size).to eq(1)
      formula = YAML.load_file(formulas.first)
      expect(formula["schema_version"]).to eq(5)
      expect(formula["spdx_license"]).to eq("OFL-1.1")
      expect(formula["license_url"]).to eq(license_url)
      expect(formula["open_license"]).to include("Open Font License")
      expect(formula["fonts"]).not_to be_empty
    end
  end

  it "returns no_fonts_found when the name filter matches no slug" do
    Dir.mktmpdir do |dir|
      stub_request(:get, "#{home}/").to_return(
        status: 200, body: '<a href="league-gothic">League Gothic</a>',
      )

      result = described_class.new(
        output_path: File.join(dir, "formulas"),
        font_name: "nonexistent", import_cache: File.join(dir, "cache"),
      ).call

      expect(result[:no_fonts_found]).to be true
    end
  end
end
