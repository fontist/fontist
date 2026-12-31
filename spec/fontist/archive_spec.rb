require "spec_helper"
require "omnizip"

RSpec.describe Fontist::Archive do
  include_context "fresh home"

  let(:euphemia_zip) do
    File.expand_path("../examples/archives/_2.6.6 Euphemia UCAS.zip", __dir__)
  end
  let(:url) { "https://example.com/euphemia.zip" }

  let(:formula_yaml) do
    <<~YAML
      schema_version: 5
      name: Archive Test
      license_url: https://example.com/ofl
      open_license: OFL 1.1
      spdx_license: OFL-1.1-RFN
      resources:
        euphemia.zip:
          urls: ["#{url}"]
      fonts:
      - name: Archive Test
        styles:
        - family_name: Archive Test
          type: Regular
          font: Euphemia UCAS Regular 2.6.6.ttf
        - family_name: Archive Test
          type: Bold
          font: Euphemia UCAS Bold 2.6.6.ttf
    YAML
  end

  before do
    stub_request(:get, url).to_return(
      status: 200,
      body: File.binread(euphemia_zip),
      headers: { "Content-Length" => File.size(euphemia_zip).to_s },
    )
    path = Fontist.formulas_path.join("archive_test.yml")
    FileUtils.mkdir_p(path.dirname)
    File.write(path, formula_yaml)
    Fontist::Index.rebuild
  end

  def create_archive(output)
    described_class.create(output, "Archive Test", no_progress: true)
  end

  it "packs the selected fonts with a manifest and checksums" do
    output = File.join(Dir.mktmpdir, "archive.zip")
    create_archive(output)

    expect(File.exist?(output)).to be true
    expect(Fontist.fonts_path.join("archive_test")).not_to exist

    manifest = described_class::Manifest.read(output)
    expect(manifest.schema_version).to eq(1)
    expect(manifest.fonts).to eq(["Archive Test"])
    entry = manifest.formulas.first
    expect(entry.key).to eq("archive_test")
    expect(entry.license_url).to eq("https://example.com/ofl")
    expect(entry.files.map { |f| File.basename(f.path) })
      .to contain_exactly("Euphemia UCAS Regular 2.6.6.ttf",
                          "Euphemia UCAS Bold 2.6.6.ttf")
    expect(entry.files.map(&:path))
      .to all(start_with("fonts/archive_test/"))
    expect(entry.files.map(&:sha256))
      .to all(match(/\A[0-9a-f]{64}\z/))
  end

  it "installs the packed files into the fontist fonts directory" do
    output = File.join(Dir.mktmpdir, "archive.zip")
    create_archive(output)

    installed = described_class.install(output)

    expect(installed.size).to eq(2)
    expect(installed).to all(start_with(Fontist.fonts_path.to_s))
    installed.each do |path|
      expect(File.exist?(path)).to be true
      expect(path).to include("archive_test")
    end
    indexed = Fontist::Indexes::FontistIndex.instance.fonts.map(&:path)
    expect(indexed).to include(*installed)
  end

  it "rejects a tampered file" do
    output = File.join(Dir.mktmpdir, "archive.zip")
    create_archive(output)

    manifest = described_class::Manifest.read(output)
    file = manifest.formulas.first.files.first
    data = nil
    Omnizip::Archive.open(output) do |archive|
      data = archive.read(file.path)
    end
    file.sha256 = "0" * 64
    evil = File.join(Dir.mktmpdir, "evil.zip")
    Omnizip::Archive.create(evil) do |archive|
      archive.add_data(described_class::Manifest::MANIFEST_NAME, manifest.to_yaml)
      archive.add_data(file.path, data)
    end

    expect { described_class.install(evil) }
      .to raise_error(Fontist::Archive::Error, /Checksum mismatch/)
  end

  it "rejects an entry path that escapes its formula directory" do
    manifest = described_class::Manifest.from_yaml(<<~YAML)
      schema_version: 1
      fonts: []
      formulas:
      - key: archive_test
        name: Archive Test
        files:
        - path: fonts/archive_test/../evil.ttf
          size: 1
    YAML

    expect { manifest.validate! }
      .to raise_error(Fontist::Archive::Error, /Unsafe archive entry path/)
  end

  it "supports the archive CLI" do
    allow(Fontist.ui).to receive(:say).and_call_original
    allow(Fontist.ui).to receive(:success).and_call_original
    allow(Fontist.ui).to receive(:error).and_call_original
    output = File.join(Dir.mktmpdir, "cli.zip")

    status = Fontist::CLI.start(
      ["archive", "create", output, "Archive Test", "--no-progress"],
      exit_on_failure: false,
    )
    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)

    status = Fontist::CLI.start(["archive", "list", output],
                                exit_on_failure: false)
    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)

    status = Fontist::CLI.start(["archive", "install", output],
                                exit_on_failure: false)
    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
    expect(Dir.glob(Fontist.fonts_path.join("archive_test", "*")).size).to eq(2)
  end
end
