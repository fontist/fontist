require "spec_helper"

RSpec.describe "Foundry request header environment expansion" do
  include_context "fresh home"

  let(:token) { "secret-foundry-token" }
  let(:url) { "https://downloads.example.com/acme/acme-display-1.0.0.zip" }

  around do |example|
    saved = ENV.fetch("FONTIST_TEST_FOUNDRY_TOKEN", nil)
    ENV["FONTIST_TEST_FOUNDRY_TOKEN"] = "secret-foundry-token"
    example.run
  ensure
    if saved.nil?
      ENV.delete("FONTIST_TEST_FOUNDRY_TOKEN")
    else
      ENV["FONTIST_TEST_FOUNDRY_TOKEN"] = saved
    end
  end

  it "expands ${NAME} placeholders in request headers from the environment" do
    stub_request(:get, url)
      .with(headers: { "Authorization" => "Bearer #{token}" })
      .to_return(status: 200, body: "font archive bytes",
                 headers: { "Content-Length" => "17" })

    request = Fontist::Utils::RequestUrl.new(
      url, { "Authorization" => "Bearer ${FONTIST_TEST_FOUNDRY_TOKEN}" }
    )
    file = nil
    avoid_cache(url) { file = Fontist::Utils::Downloader.download(request) }

    expect(File.binread(file.path)).to eq("font archive bytes")
  end

  it "expands headers stored in a formula's url + headers entry" do
    formula = Fontist::Formula.from_yaml(<<~YAML)
      schema_version: 5
      name: Private Font
      resources:
        private.zip:
          urls:
            - url: #{url}
              headers:
                Authorization: Bearer ${FONTIST_TEST_FOUNDRY_TOKEN}
      fonts: []
    YAML
    request = Fontist::Helpers.url_object(formula.resources.first.urls.first)
    stub_request(:get, url)
      .with(headers: { "Authorization" => "Bearer #{token}" })
      .to_return(status: 200, body: "archive",
                 headers: { "Content-Length" => "7" })

    file = nil
    avoid_cache(url) { file = Fontist::Utils::Downloader.download(request) }

    expect(File.binread(file.path)).to eq("archive")
  end

  it "raises a clear error when the referenced env var is missing" do
    ENV.delete("FONTIST_TEST_FOUNDRY_TOKEN")
    request = Fontist::Utils::RequestUrl.new(
      url, { "Authorization" => "Bearer ${FONTIST_TEST_FOUNDRY_TOKEN}" }
    )

    expect do
      avoid_cache(url) { Fontist::Utils::Downloader.download(request) }
    end.to raise_error(Fontist::Errors::InvalidResourceError,
                       /FONTIST_TEST_FOUNDRY_TOKEN/)
  end
end
