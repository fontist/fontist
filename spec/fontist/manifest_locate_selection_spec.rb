require "spec_helper"

RSpec.describe Fontist::ManifestFont do
  # fontist/fontist#591: a locate request hands a renderer one static cut per
  # style and weight — the fontist-managed file before any user or system
  # copy, the weights named instances carry under their own families, and a
  # variable file only when the request asked for one.
  let(:dir) { Dir.mktmpdir }
  after { FileUtils.remove_entry(dir) }

  def font_copy(name, fixture)
    path = File.join(dir, name)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.cp(File.join("spec", "examples", "fonts", fixture), path)
    path
  end

  def entry(path, type, family: "Inter", preferred_family: nil,
            preferred_subfamily: nil, variable: false)
    Fontist::SystemIndexFont.new(
      path: path,
      full_name: "Inter #{type}",
      family_name: family,
      preferred_family_name: preferred_family,
      preferred_subfamily_name: preferred_subfamily,
      subfamily: type,
      format: "ttf",
      variable_font: variable,
    )
  end

  let(:fontist_regular) { font_copy("inter/Inter-Regular.ttf", "overpass-regular.otf") }
  let(:user_regular) { font_copy("user/Inter-Regular.otf", "overpass-regular.otf") }
  let(:vf_regular) { font_copy("inter/Inter[opsz,wght].ttf", "WorkSans-VF.ttf") }
  let(:vf_italic) { font_copy("inter/Inter-Italic[opsz,wght].ttf", "WorkSans-VF.ttf") }
  let(:heavy_cut) { font_copy("inter/Inter-SemiBold.ttf", "Lato-Heavy.ttf") }

  let(:regular_cuts) do
    [
      entry(fontist_regular, "Regular"),
      entry(vf_regular, "Regular", variable: true),
      entry(user_regular, "Regular"),
    ]
  end
  let(:italic_cuts) { [entry(vf_italic, "Italic", variable: true)] }
  let(:heavy_cuts) do
    [entry(heavy_cut, "Regular", family: "Inter Heavy",
           preferred_family: "Inter", preferred_subfamily: "Heavy")]
  end

  before do
    allow(Fontist::SystemFont).to receive(:find_styles) do |_font, style|
      case style
      when nil then regular_cuts + italic_cuts
      when "Regular" then regular_cuts
      when "Italic" then italic_cuts
      end
    end
    allow(Fontist::SystemFont).to receive(:typographic_family_cuts) do |_font, style|
      style.nil? || style == "Regular" ? heavy_cuts : []
    end
    allow(Fontist::SystemFont).to receive(:sibling_family_cuts).and_return([])
  end

  def cut(font, label, weight)
    font.group_paths(locations: true).fetch([label, weight])
  end

  it "returns the fontist static cut, one path per style and weight" do
    font = described_class.new(name: "Inter")

    expect(cut(font, "Regular", 400)["paths"]).to eq([fontist_regular])
    expect(cut(font, "Italic", 400)["paths"]).to eq([vf_italic])
  end

  it "includes the weight a named-instance family carries, under its own label" do
    font = described_class.new(name: "Inter")

    expect(cut(font, "Heavy", 800)["paths"]).to eq([heavy_cut])
  end

  # A variable file's own weight is one point on its axis range, not the
  # weight of the cut it sits beside: a user-installed variable font whose
  # OS/2 says 100 must not answer for the static Regular 400
  # (fontist/fontist#601).
  context "when the variable font reports a different weight than the static" do
    before do
      allow(Fontist::Weights).to receive(:file_weight).and_call_original
      allow(Fontist::Weights).to receive(:file_weight)
        .with(vf_regular, font_index: nil).and_return(100)
      allow(Fontist::Weights).to receive(:file_weight)
        .with(vf_italic, font_index: nil).and_return(100)
    end

    it "keeps the fontist static cut and drops the variable file covering it" do
      font = described_class.new(name: "Inter")

      expect(cut(font, "Regular", 400)["paths"]).to eq([fontist_regular])
      expect(font.group_paths(locations: true).keys)
        .not_to include(["Regular", 100])
    end

    it "reports the style from the static file" do
      response = described_class.new(name: "Inter").to_response(locations: true)
      regular = response.to_hash["styles"]["Regular"]

      expect(regular["paths"]).to eq([fontist_regular])
      expect(regular["weight"]).to eq(400)
    end

    it "still serves a label that has no static from the variable file" do
      font = described_class.new(name: "Inter")

      expect(cut(font, "Italic", 100)["paths"]).to eq([vf_italic])
    end
  end

  it "carries each cut's weight into the response" do
    response = described_class.new(name: "Inter").to_response(locations: true)
    regular = response.styles.find { |style| style.type == "Regular" }
    heavy = response.styles.find { |style| style.type == "Heavy" }

    expect(regular.weight).to eq(400)
    expect(heavy.weight).to eq(800)
    expect(response.to_hash["styles"]["Heavy"]["weight"]).to eq(800)
  end

  it "a variable request returns the variable file of each style" do
    font = described_class.new(name: "Inter", variable: true)

    expect(cut(font, "Regular", 400)["paths"]).to eq([vf_regular])
  end

  it "an all_variants request keeps every file" do
    font = described_class.new(name: "Inter", all_variants: true)

    expect(cut(font, "Regular", 400)["paths"].size).to eq(3)
  end

  it "a request naming styles returns one path per named style" do
    font = described_class.new(name: "Inter", styles: ["Regular"])
    paths = font.style_paths(locations: true).map(&:path)

    expect(paths).to include(fontist_regular, heavy_cut)
    expect(paths).not_to include(vf_italic)
  end

  # metanorma/metanorma-pdfa#134: faces of one font collection share the
  # file path but carry their own OS/2 weight; each face must report its own
  # weight and every face must survive the lookup.
  context "when faces share a font collection file" do
    let(:collection) do
      font_copy("noto/NotoSansOriya.ttc", "NotoSansOriya.ttc")
    end

    def collection_face(index, style)
      Fontist::SystemIndexFont.new(
        path: collection,
        full_name: "Noto Sans Oriya #{style}",
        family_name: "Noto Sans Oriya",
        subfamily: style,
        format: "ttc",
        variable_font: false,
        collection_index: index,
      )
    end

    let(:collection_cuts) do
      [collection_face(0, "Regular"), collection_face(1, "Bold")]
    end

    before do
      allow(Fontist::SystemFont).to receive(:find_styles) do |_font, style|
        case style
        when nil then collection_cuts
        else collection_cuts.select { |cut| cut.type == style }
        end
      end
      allow(Fontist::SystemFont).to receive(:typographic_family_cuts)
        .and_return([])
    end

    it "weights each collection face by its own face data" do
      font = described_class.new(name: "Noto Sans Oriya")
      groups = font.group_paths(locations: true)

      expect(groups.fetch(["Regular", 400])["paths"]).to eq([collection])
      expect(groups.fetch(["Bold", 700])["paths"]).to eq([collection])
    end

    it "keeps every face of the collection when no style is named" do
      font = described_class.new(name: "Noto Sans Oriya")

      expect(font.group_paths(locations: true).keys)
        .to contain_exactly(["Regular", 400], ["Bold", 700])
    end

    it "answers a named style from the matching collection face" do
      font = described_class.new(name: "Noto Sans Oriya", styles: ["Bold"])
      bold = font.to_response(locations: true).styles.first

      expect(bold.type).to eq("Bold")
      expect(bold.weight).to eq(700)
    end
  end
end
