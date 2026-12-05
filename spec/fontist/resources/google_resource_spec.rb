require "spec_helper"
require_relative "../../../lib/fontist/resources/google_resource"

RSpec.describe Fontist::Resources::GoogleResource do
  describe "#font_urls (private)" do
    subject(:google_resource) { described_class.new(resource) }

    context "with legacy full-URL files (files == urls)" do
      let(:resource) do
        double(
          "Resource",
          files: [
            "https://fonts.gstatic.com/s/roboto/v30/Roboto-Regular.ttf",
            "https://fonts.gstatic.com/s/roboto/v30/Roboto-Bold.ttf",
          ],
          urls: [
            "https://fonts.gstatic.com/s/roboto/v30/Roboto-Regular.ttf",
            "https://fonts.gstatic.com/s/roboto/v30/Roboto-Bold.ttf",
          ],
        )
      end

      it "uses files directly as URLs (legacy behavior)" do
        urls = google_resource.send(:font_urls, ["Roboto-Regular.ttf"])
        expect(urls).to eq(["https://fonts.gstatic.com/s/roboto/v30/Roboto-Regular.ttf"])
      end
    end

    context "with no urls field (legacy v4)" do
      let(:resource) do
        double(
          "Resource",
          files: [
            "https://fonts.gstatic.com/s/roboto/v30/Roboto-Regular.ttf",
          ],
          urls: [],
        )
      end

      it "falls back to legacy behavior" do
        urls = google_resource.send(:font_urls, ["Roboto-Regular.ttf"])
        expect(urls).to eq(["https://fonts.gstatic.com/s/roboto/v30/Roboto-Regular.ttf"])
      end
    end
  end

  describe "#files with a source name longer than the filesystem limit" do
    # fontist/fontist#586: the download cache writes the 255-character cut of
    # the URL basename; a style's source_font may carry the full name or that
    # cut, and either must select the URL.
    let(:long_name) { "#{'a' * 259}.ttf" }
    let(:cut_name) { Fontist::Utils::SafeFilename.truncate(long_name) }
    let(:resource) do
      Fontist::Resource.new(
        name: "ttf_static",
        files: ["https://fonts.gstatic.com/s/x/v1/#{long_name}",
                "https://fonts.gstatic.com/s/x/v1/Other-Regular.ttf"],
      )
    end
    # The download cache hands back the file under the cut basename.
    before do
      allow(Fontist::Utils::Downloader).to receive(:download) do |url, *|
        name = Fontist::Utils::SafeFilename.truncate(File.basename(url.to_s))
        path = File.join(Dir.mktmpdir, name)
        File.write(path, "font bytes")
        Struct.new(:path).new(path)
      end
    end

    def yielded_names(google_resource, source_names)
      names = []
      google_resource.files(source_names) { |path| names << File.basename(path) }
      names
    end

    it "selects the URL for the full source name and yields the cut file name" do
      expect(yielded_names(described_class.new(resource), [long_name])).to eq([cut_name])
    end

    it "selects the same URL when the formula carries the cut name" do
      expect(yielded_names(described_class.new(resource), [cut_name])).to eq([cut_name])
    end

    it "still matches a name that fits" do
      expect(yielded_names(described_class.new(resource), ["Other-Regular.ttf"]))
        .to eq(["Other-Regular.ttf"])
    end
  end
end
