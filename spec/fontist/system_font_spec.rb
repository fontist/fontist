require "spec_helper"

RSpec.describe Fontist::SystemFont do
  describe ".find" do
    context "with a valid existing font" do
      it "returns the complete font path" do
        fresh_fonts_and_formulas do
          example_font("DejaVuSerif.ttf")

          paths = Fontist::SystemFont.find("DejaVu Serif")
          expect(paths.first).to include("DejaVuSerif.ttf")
        end
      end
    end

    context "with valid font name" do
      it "returns the complete font path" do
        stub_system_index_path do
          no_fonts do
            example_font_to_fontist("CAMBRIA.TTC")

            # Rebuild indexes to ensure font is findable
            Fontist::Indexes::FontistIndex.instance.rebuild
            Fontist::Indexes::SystemIndex.instance.rebuild

            paths = Fontist::SystemFont.find("Cambria")
            expect(paths).to include(include("CAMBRIA.TTC"))
          end
        end
      end
    end

    context "with invalid font" do
      it "returns nil to the caller" do
        fresh_fonts_and_formulas do
          expect(Fontist::SystemFont.find("invalid-font.ttf")).to be_nil
        end
      end
    end

    context "filename not include full style" do
      it "returns only requested style" do
        stub_system_index_path do
          no_fonts do
            example_font_to_system("ariali.ttf")
            example_font_to_system("arialbi.ttf")

            result = Fontist::SystemFont.find_styles("Arial", "Italic")
            paths = result.map(&:path)
            expect(paths).to match [include("ariali.ttf")]
            expect(paths).not_to include(include("arialbi.ttf"))
          end
        end
      end
    end

    context "collection fonts" do
      it "could return all collection fonts" do
        stub_system_index_path do
          no_fonts do
            example_font_to_system("Times.ttc")

            ["Regular", "Italic", "Bold", "Bold Italic"].each do |style|
              result = Fontist::SystemFont.find_styles("Times", style)
              paths = result.map(&:path)
              expect(paths).to match [include("Times.ttc")]
            end
          end
        end
      end
    end

    context "system font has bad magic number" do
      include_context "fresh home"
      include_context "system fonts"

      before { example_font_to_system("NISC18030.ttf") }

      it "ignores this font, returns nil" do
        expect(Fontist::SystemFont.find("GB18030 Bitmap")).to be_nil
      end
    end
  end

  describe ".sibling_family_cuts" do
    # fontist/fontist#607: a width-combined family's weight instances join
    # the width family through their own RIBBI families; a suffix that
    # names more than a weight never joins the plain one.
    def entry(family, type, preferred: nil, preferred_subfamily: nil)
      Fontist::SystemIndexFont.new(
        path: "/fonts/#{family}-#{type}.ttf",
        full_name: "#{family} #{type}", family_name: family,
        preferred_family_name: preferred,
        preferred_subfamily_name: preferred_subfamily,
        subfamily: type, format: "ttf", variable_font: false,
      )
    end

    let(:plain_light) do
      entry("Noto Sans Light", "Regular",
            preferred: "Noto Sans", preferred_subfamily: "Light")
    end
    let(:condensed_light) do
      entry("Noto Sans Condensed Light", "Regular",
            preferred: "Noto Sans", preferred_subfamily: "Condensed Light")
    end

    before do
      allow(Fontist::Indexes::FontistIndex.instance).to receive(:fonts)
        .and_return([plain_light, condensed_light])
      allow(Fontist::Indexes::UserIndex.instance).to receive(:fonts)
        .and_return([])
      allow(Fontist::Indexes::SystemIndex.instance).to receive(:fonts)
        .and_return([])
    end

    it "joins the width family's weight instances through their own families" do
      cuts = described_class.sibling_family_cuts("Noto Sans Condensed")

      expect(cuts).to contain_exactly(condensed_light)
    end

    it "keeps the plain family free of width-combining cuts" do
      cuts = described_class.sibling_family_cuts("Noto Sans")

      expect(cuts).to contain_exactly(plain_light)
    end

    it "honors a named style" do
      cuts = described_class.sibling_family_cuts("Noto Sans", "Italic")

      expect(cuts).to be_empty
    end
  end
end
