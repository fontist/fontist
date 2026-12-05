require "spec_helper"

RSpec.describe Fontist::ManifestFont do
  # fontist/fontist#591: a locate request hands a renderer one file per
  # style — the fontist-managed static cut before any user or system copy,
  # and a variable file only when the request asked for one. Before, every
  # copy the three indexes held came back, the stale variable install among
  # them.
  def entry(path, type, variable: false)
    Fontist::SystemIndexFont.new(
      path: path,
      full_name: "Inter #{type}",
      family_name: "Inter",
      subfamily: type,
      format: "ttf",
      variable_font: variable,
    )
  end

  let(:regular_cuts) do
    [
      entry("/fontist/fonts/inter/Inter-Regular.ttf", "Regular"),
      entry("/fontist/fonts/inter/Inter[opsz,wght].ttf", "Regular", variable: true),
      entry("/Library/Fonts/Inter-Regular.otf", "Regular"),
    ]
  end
  let(:italic_cuts) do
    [entry("/fontist/fonts/inter/Inter-Italic[opsz,wght].ttf", "Italic", variable: true)]
  end

  before do
    allow(Fontist::SystemFont).to receive(:find_styles) do |_font, style|
      case style
      when nil then regular_cuts + italic_cuts
      when "Regular" then regular_cuts
      when "Italic" then italic_cuts
      end
    end
  end

  def paths_for(font, type)
    font.group_paths(locations: true).fetch(type)["paths"]
  end

  it "a plain request returns the fontist static cut, one path per style" do
    font = described_class.new(name: "Inter")

    expect(paths_for(font, "Regular")).to eq(["/fontist/fonts/inter/Inter-Regular.ttf"])
    expect(paths_for(font, "Italic"))
      .to eq(["/fontist/fonts/inter/Inter-Italic[opsz,wght].ttf"])
  end

  it "a variable request returns the variable file of each style" do
    font = described_class.new(name: "Inter", variable: true)

    expect(paths_for(font, "Regular")).to eq(["/fontist/fonts/inter/Inter[opsz,wght].ttf"])
    expect(paths_for(font, "Italic"))
      .to eq(["/fontist/fonts/inter/Inter-Italic[opsz,wght].ttf"])
  end

  it "an all_variants request keeps every file" do
    font = described_class.new(name: "Inter", all_variants: true)

    expect(paths_for(font, "Regular").size).to eq(3)
  end

  it "a request naming styles returns one path per named style" do
    font = described_class.new(name: "Inter", styles: ["Regular"])

    expect(font.style_paths(locations: true).map(&:path))
      .to eq(["/fontist/fonts/inter/Inter-Regular.ttf"])
  end
end
