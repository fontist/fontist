require "spec_helper"
require "omnizip"

RSpec.describe Fontist::Import::FontsquirrelImporter do
  let(:api_list_url) { "https://www.fontsquirrel.com/api/fontlist/all" }
  let(:open_url) { "https://www.fontsquirrel.com/fonts/download/open-test" }
  let(:proprietary_url) do
    "https://www.fontsquirrel.com/fonts/download/proprietary-test"
  end
  let(:dejavu) do
    File.expand_path("../../examples/fonts/DejaVuSerif.ttf", __dir__)
  end
  let(:euphemia_zip) do
    File.expand_path("../../examples/archives/_2.6.6 Euphemia UCAS.zip",
                     __dir__)
  end
  let(:font_list_json) do
    Fontist::JSON.dump([
      { "family_name" => "Open Test", "family_urlname" => "open-test",
        "classification" => "Serif" },
      { "family_name" => "Proprietary Test",
        "family_urlname" => "proprietary-test",
        "classification" => "Sans Serif" },
    ])
  end

  def build_open_zip(path)
    Omnizip::Archive.create(path) do |archive|
      archive.add_file(dejavu, "DejaVuSerif.ttf")
      archive.add_data("OFL.txt", "SIL Open Font License, Version 1.1")
    end
    path
  end

  it "imports open-licensed archives and skips archives without an open license" do
    Dir.mktmpdir do |dir|
      zip = build_open_zip(File.join(dir, "open.zip"))
      output = File.join(dir, "formulas")

      stub_request(:get, api_list_url).to_return(status: 200,
                                                  body: font_list_json)
      stub_request(:get, open_url).to_return(status: 200,
                                             body: File.binread(zip))
      stub_request(:get, proprietary_url).to_return(
        status: 200, body: File.binread(euphemia_zip)
      )

      result = described_class.new(
        output_path: output, import_cache: File.join(dir, "cache"),
        schema_version: 5,
      ).call

      expect(result[:successful]).to eq(1)
      expect(result[:skipped]).to eq(1)
      expect(result[:failed]).to eq(0)
      formulas = Dir[File.join(output, "*.yml")]
      expect(formulas.size).to eq(1)
      formula = YAML.load_file(formulas.first)
      expect(formula["spdx_license"]).to eq("OFL-1.1")
      expect(formula["open_license"]).to include("Open Font License")
    end
  end

  it "filters by classification" do
    Dir.mktmpdir do |dir|
      zip = build_open_zip(File.join(dir, "open.zip"))
      output = File.join(dir, "formulas")

      stub_request(:get, api_list_url).to_return(status: 200,
                                                  body: font_list_json)
      stub_request(:get, open_url).to_return(status: 200,
                                             body: File.binread(zip))

      result = described_class.new(
        output_path: output, import_cache: File.join(dir, "cache"),
        classification: "serif",
      ).call

      expect(result[:successful]).to eq(1)
      expect(result[:skipped]).to eq(0)
      expect(Dir[File.join(output, "*.yml")].size).to eq(1)
    end
  end

  it "can import archives without a recognized open license with license: any" do
    Dir.mktmpdir do |dir|
      output = File.join(dir, "formulas")

      stub_request(:get, api_list_url).to_return(status: 200,
                                                  body: font_list_json)
      stub_request(:get, proprietary_url).to_return(
        status: 200, body: File.binread(euphemia_zip)
      )

      result = described_class.new(
        output_path: output, font_name: "proprietary",
        license: "any", import_cache: File.join(dir, "cache"),
      ).call

      expect(result[:successful]).to eq(1)
      expect(Dir[File.join(output, "*.yml")].size).to eq(1)
    end
  end
end

RSpec.describe Fontist::Import::LicenseDetector do
  it "recognizes common open licenses" do
    expect(described_class.detect("SIL Open Font License, Version 1.1"))
      .to eq("OFL-1.1")
    expect(described_class.detect("Apache License, Version 2.0"))
      .to eq("Apache-2.0")
    expect(described_class.detect(
             "Permission is hereby granted, free of charge, to any person " \
             "obtaining a copy",
           )).to eq("MIT")
  end

  it "returns nil for unknown or empty text" do
    expect(described_class.detect("")).to be_nil
    expect(described_class.detect("All rights reserved.")).to be_nil
  end
end
