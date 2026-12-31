require "spec_helper"

RSpec.describe "Fontist::Import::CreateFormula headers" do
  let(:archive) do
    File.expand_path("../../examples/archives/source_example.zip", __dir__)
  end

  around do |example|
    Dir.mktmpdir do |tmp|
      Dir.chdir(tmp) { example.run }
    end
  end

  describe "generated formula" do
    it "records per-url headers in the url + headers shape" do
      path = Fontist::Import::CreateFormula.new(
        archive,
        header: ["Accept: application/octet-stream",
                 "Authorization: token secret"],
      ).call

      formula = YAML.load_file(path)
      resource = formula["resources"].values.first
      expect(resource["urls"]).to eq(
        [
          {
            "url" => archive,
            "headers" => {
              "Accept" => "application/octet-stream",
              "Authorization" => "token secret",
            },
          },
        ],
      )

      parsed = Fontist::Formula.from_file(path)
      request = Fontist::Helpers.url_object(parsed.resources.first.urls.first)
      expect(request.url).to eq(archive)
      expect(request.headers).to eq(
        "Accept" => "application/octet-stream",
        "Authorization" => "token secret",
      )
    end

    it "keeps plain URLs when no header is given" do
      path = Fontist::Import::CreateFormula.new(archive).call

      formula = YAML.load_file(path)
      resource = formula["resources"].values.first
      expect(resource["urls"]).to eq([archive])
    end

    it "does not attach headers to mirror URLs" do
      mirror = File.expand_path("../../examples/archives/Lato2OFL.zip", __dir__)
      path = Fontist::Import::CreateFormula.new(
        archive,
        header: "Authorization: token secret",
        mirror: [mirror],
        skip_sha: true,
      ).call

      formula = YAML.load_file(path)
      urls = formula["resources"].values.first["urls"]
      expect(urls.first).to eq(
        "url" => archive,
        "headers" => { "Authorization" => "token secret" },
      )
      expect(urls.last).to eq(mirror)
    end

    it "rejects a malformed header" do
      expect do
        Fontist::Import::CreateFormula.new(archive, header: ["NoColon"]).call
      end.to raise_error(ArgumentError, /Invalid header "NoColon"/)
    end
  end

  describe "downloading the archive" do
    let(:url) { "https://example.com/fonts/source_example.zip" }
    let(:body) { File.binread(archive) }
    let(:import_cache) { Pathname.new(Dir.mktmpdir("fontist-import-cache")) }

    after { FileUtils.rm_rf(import_cache) }

    it "sends the custom headers with the download request" do
      stub_request(:get, url)
        .with(headers: { "Authorization" => "token secret" })
        .to_return(status: 200, body: body,
                   headers: { "Content-Length" => body.bytesize.to_s })

      path = Fontist::Import::CreateFormula.new(
        url,
        header: "Authorization: token secret",
        import_cache: import_cache,
      ).call

      formula = YAML.load_file(path)
      expect(formula["resources"].keys).to eq(["source_example.zip"])
    end
  end

  describe "CLI option" do
    it "accepts repeatable --header options" do
      path = Fontist::CLI.start(
        ["create-formula", archive,
         "--header", "Accept: application/octet-stream",
         "--header", "Authorization: token secret"],
        exit_on_failure: false,
      )

      expect(path).to eq(Fontist::CLI::STATUS_SUCCESS)
      formula = YAML.load_file(Dir["*.yml"].first)
      headers = formula["resources"].values.first["urls"].first["headers"]
      expect(headers).to eq(
        "Accept" => "application/octet-stream",
        "Authorization" => "token secret",
      )
    end
  end
end
