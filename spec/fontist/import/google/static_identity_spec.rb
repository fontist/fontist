require "spec_helper"

RSpec.describe Fontist::Import::Google::StaticIdentity do
  # fontist/fontist#612: a Google static can be misbuilt upstream with
  # another cut's name tables; the API variant is the identity of record
  # when the two disagree.
  def metadata(family:, subfamily:, weight:)
    Fontist::Import::Models::FontMetadata.new(
      family_name: family, subfamily_name: subfamily, weight: weight,
    )
  end

  describe ".parse_variant" do
    it "reads API weight keys" do
      expect(described_class.parse_variant("100")).to eq(weight: 100,
                                                         italic: false)
      expect(described_class.parse_variant("300italic"))
        .to eq(weight: 300, italic: true)
    end

    it "reads the regular and italic keys" do
      expect(described_class.parse_variant("regular"))
        .to eq(weight: 400, italic: false)
      expect(described_class.parse_variant("italic"))
        .to eq(weight: 400, italic: true)
    end

    it "returns nil for an unknown key" do
      expect(described_class.parse_variant("slnt")).to be_nil
    end
  end

  describe ".overrides" do
    it "rebuilds a misbuilt static from the API identity" do
      # Blinker v13's Light static: ExtraLight's name tables, OS/2 300.
      light = metadata(family: "Blinker ExtraLight", subfamily: "Regular",
                       weight: 300)

      expect(described_class.overrides(
               api_family: "Blinker", variant: "300", metadata: light,
             )).to eq(
               family_name: "Blinker Light", type: "Regular",
               full_name: "Blinker Light", post_script_name: "Blinker-Light",
               preferred_family_name: "Blinker", preferred_type: "Light"
             )
    end

    it "keeps the italic token of the misbuilt cut" do
      light_italic = metadata(family: "Blinker ExtraLight Italic",
                              subfamily: "Italic", weight: 300)

      expect(described_class.overrides(
               api_family: "Blinker", variant: "300italic",
               metadata: light_italic
             )).to include(
               family_name: "Blinker Light", type: "Italic",
               preferred_type: "Light Italic",
               post_script_name: "Blinker-LightItalic"
             )
    end

    it "keeps RIBBI weights inside the base family" do
      bold = metadata(family: "Blinker ExtraBold", subfamily: "Regular",
                      weight: 700)

      expect(described_class.overrides(
               api_family: "Blinker", variant: "700", metadata: bold,
             )).to include(
               family_name: "Blinker", type: "Bold",
               post_script_name: "Blinker-Bold"
             )
    end

    it "trusts names that agree with the file's built weight" do
      thin = metadata(family: "Blinker Thin", subfamily: "Regular",
                      weight: 100)

      expect(described_class.overrides(
               api_family: "Blinker", variant: "100", metadata: thin,
             )).to be_nil
    end

    it "trusts self-consistent names even under another variant" do
      # A static served as variant 700 whose names and OS/2 agree on
      # Regular: the names are the file's truth, the variant is not.
      font = metadata(family: "Vf Demo", subfamily: "Regular", weight: 400)

      expect(described_class.overrides(
               api_family: "Vf Demo", variant: "700", metadata: font,
             )).to be_nil
    end

    it "trusts a nonstandard OS/2 when the names match the variant" do
      # Work Sans ExtraLight is served as variant 200 with OS/2 250.
      extralight = metadata(family: "Work Sans ExtraLight",
                            subfamily: "Regular", weight: 250)

      expect(described_class.overrides(
               api_family: "Work Sans", variant: "200", metadata: extralight,
             )).to be_nil
    end

    it "returns nil for a variant it cannot read" do
      font = metadata(family: "Blinker", subfamily: "Regular", weight: 400)

      expect(described_class.overrides(
               api_family: "Blinker", variant: "slnt", metadata: font,
             )).to be_nil
    end
  end
end
