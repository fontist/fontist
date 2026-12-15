require "spec_helper"

RSpec.describe Fontist::Weights do
  describe ".canonical_for" do
    it "maps canonical CSS keywords" do
      expect(described_class.canonical_for("Regular")).to eq(400)
      expect(described_class.canonical_for("Bold")).to eq(700)
      expect(described_class.canonical_for("Light")).to eq(300)
      expect(described_class.canonical_for("Medium")).to eq(500)
      expect(described_class.canonical_for("SemiBold")).to eq(600)
      expect(described_class.canonical_for("Black")).to eq(900)
      expect(described_class.canonical_for("Thin")).to eq(100)
    end

    it "maps multi-word and spaced variants" do
      expect(described_class.canonical_for("Semi Bold")).to eq(600)
      expect(described_class.canonical_for("ExtraLight")).to eq(200)
      expect(described_class.canonical_for("Extra Bold")).to eq(800)
      expect(described_class.canonical_for("Normal")).to eq(400)
    end

    it "extracts the weight from a combined style name" do
      expect(described_class.canonical_for("Bold Italic")).to eq(700)
      expect(described_class.canonical_for("Light Oblique")).to eq(300)
    end

    it "returns nil for nonstandard names" do
      expect(described_class.canonical_for("Book")).to be_nil
      expect(described_class.canonical_for("Text")).to be_nil
      expect(described_class.canonical_for("Display")).to be_nil
      expect(described_class.canonical_for(nil)).to be_nil
    end
  end

  describe ".file_weight" do
    let(:regular) { examples_font_path("overpass-regular.otf") }
    let(:heavy) { examples_font_path("Lato-Heavy.ttf") }

    it "reads OS/2.usWeightClass from a real font file" do
      expect(described_class.file_weight(regular)).to eq(400)
    end

    it "reads a non-regular weight" do
      expect(described_class.file_weight(heavy)).to eq(800)
    end

    it "returns nil for a missing path" do
      expect(described_class.file_weight(nil)).to be_nil
      expect(described_class.file_weight("/nonexistent.ttf")).to be_nil
    end

    it "reads the weight of the requested face in a font collection" do
      collection = examples_font_path("NotoSansOriya.ttc")

      expect(described_class.file_weight(collection)).to eq(400)
      expect(described_class.file_weight(collection, font_index: 1)).to eq(700)
    end
  end

  describe ".resolve" do
    let(:regular) { examples_font_path("overpass-regular.otf") }
    let(:heavy) { examples_font_path("Lato-Heavy.ttf") }

    it "prefers the declared weight over everything (Layer 2 wins)" do
      expect(described_class.resolve("Bold", 400, regular)).to eq(400)
    end

    it "falls back to the file's OS/2 value (Tier 1)" do
      expect(described_class.resolve("Bold", nil, regular)).to eq(400)
    end

    it "lets the file value win over a disagreeing name mapping" do
      # Lato-Heavy carries OS/2=800 while "Heavy" canonically maps to 900:
      # the file's own value stands, and a real disagreement like this one
      # is exactly the case a formula `weight:` declaration exists for.
      expect(described_class.resolve("Heavy", nil, heavy)).to eq(800)
    end

    it "falls back to the canonical name mapping when no file (Tier 2)" do
      expect(described_class.resolve("SemiBold", nil, "/nonexistent.ttf"))
        .to eq(600)
    end

    it "reads the file weight from the requested face in a font collection" do
      collection = examples_font_path("NotoSansOriya.ttc")

      expect(described_class.resolve("Bold", nil, collection, font_index: 1))
        .to eq(700)
    end

    it "returns nil when nothing can establish a weight" do
      expect(described_class.resolve("Book", nil, "/nonexistent.ttf"))
        .to be_nil
    end
  end

  describe ".pure_weight_name?" do
    # fontist/fontist#607: only a pure weight suffix lets a sibling family
    # join a requested family; a width token beside the weight token names
    # a different family's cut.
    it "accepts a weight, with or without an italic token" do
      expect(described_class.pure_weight_name?("Light")).to be true
      expect(described_class.pure_weight_name?("SemiBold")).to be true
      expect(described_class.pure_weight_name?("Extra Light")).to be true
      expect(described_class.pure_weight_name?("SemiBold Italic")).to be true
    end

    it "rejects a suffix that names more than a weight" do
      expect(described_class.pure_weight_name?("Condensed Light")).to be false
      expect(described_class.pure_weight_name?("SemiCondensed ExtraLight")).to be false
      expect(described_class.pure_weight_name?("Display")).to be false
    end

    it "rejects a nil suffix" do
      expect(described_class.pure_weight_name?(nil)).to be false
    end
  end
end
