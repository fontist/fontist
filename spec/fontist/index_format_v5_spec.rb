# frozen_string_literal: true

require "spec_helper"

RSpec.describe "index format v5 face traits" do
  let(:fonts_dir) { File.expand_path("../fixtures/fonts", __dir__) }
  let(:examples_dir) { File.expand_path("../examples/fonts", __dir__) }

  it "is the current index generation" do
    expect(Fontist::SystemIndexFontCollection::INDEX_FORMAT_VERSION).to eq(5)
  end

  describe "SystemIndexFont traits" do
    it "round-trips the v5 traits through YAML" do
      face = Fontist::SystemIndexFont.new(
        path: "/fonts/Kepler-Bold.otf",
        full_name: "Kepler Std Bold",
        family_name: "Kepler Std",
        subfamily: "Bold Display",
        preferred_family_name: "Kepler Std",
        preferred_subfamily_name: "Bold Display",
        format: "otf",
        postscript_name: "KeplerStd-Bold",
        wws_family_name: "Kepler Std Display",
        wws_subfamily_name: "Bold",
        family_aliases: ["Kepler Std Legacy"],
        style_aliases: ["BoldText"],
        kind: "variable",
        font_class: "serif",
        group: "western",
        native_name: nil,
        weight: 700,
        italic: false,
        axis_facts: [
          Fontist::VariationAxis.new(tag: "wght", name: "Weight", min: 100.0,
                                     default: 400.0, max: 900.0),
        ],
      )

      restored = Fontist::SystemIndexFont.from_yaml(face.to_yaml)

      expect(restored.postscript_name).to eq("KeplerStd-Bold")
      expect(restored.wws_family_name).to eq("Kepler Std Display")
      expect(restored.wws_subfamily_name).to eq("Bold")
      expect(restored.family_aliases).to eq(["Kepler Std Legacy"])
      expect(restored.style_aliases).to eq(["BoldText"])
      expect(restored.kind).to eq("variable")
      expect(restored.font_class).to eq("serif")
      expect(restored.group).to eq("western")
      expect(restored.weight).to eq(700)
      expect(restored.italic).to be(false)
      expect(restored.axis_facts.first.tag).to eq("wght")
      expect(restored.axis_facts.first.min).to eq(100.0)
    end

    it "keeps the v4 entry shape readable without the new traits" do
      legacy = <<~YAML
        ---
        - :path: "/Library/Fonts/A.ttf"
          :full_name: A
          :family_name: A
          :type: Regular
      YAML
      entry = Fontist::SystemIndexFontCollection.from_yaml(legacy).fonts.first
      expect(entry.family_name).to eq("A")
      expect(entry.wws_family_name).to be_nil
      expect(entry.postscript_name).to be_nil
      expect(entry.family_aliases).to be_nil
    end
  end

  describe "index building" do
    let(:collection) { Fontist::SystemIndexFontCollection.new }

    it "fills postscript name, style traits and kind for scan-row entries" do
      entries = collection.send(
        :detect_paths,
        [File.join(fonts_dir, "DejaVuSerif.ttf"),
         File.join(fonts_dir, "overpass-bold.otf"),
         File.join(fonts_dir, "MonaSansVF", "MonaSansMonoVF[wght].ttf")],
      )
      serif = entries.find { |e| e.path.end_with?("DejaVuSerif.ttf") }
      expect(serif.postscript_name).to eq("DejaVuSerif")
      expect(serif.weight).to be_nil
      expect(serif.italic).to be(false)
      expect(serif.kind).to eq("truetype")

      bold = entries.find { |e| e.path.end_with?("overpass-bold.otf") }
      expect(bold.postscript_name).to eq("Overpass-Bold")
      expect(bold.weight).to eq(700)
      expect(bold.kind).to eq("opentype")

      variable = entries.find do |e|
        e.path.end_with?("MonaSansMonoVF[wght].ttf")
      end
      expect(variable.kind).to eq("variable")
      expect(variable.variable_font).to be(true)
    end

    it "fills the same traits on the per-file path" do
      path = File.join(fonts_dir, "DejaVuSerif.ttf")
      old = nil
      allow(Fontist.ui).to receive(:warn)
      allow(Fontist.ui).to receive(:error)
      allow(Fontist.ui).to receive(:debug)
      old = collection.send(:detect_fonts, path)
      new_entries = collection.send(:detect_paths, [path])
      expect(new_entries.first.to_yaml).to eq(Array(old).first.to_yaml)
    end

    it "fills traits on collection faces" do
      dir = Dir.mktmpdir
      ttc = File.join(dir, "NotoSansOriya.ttc")
      FileUtils.cp(File.join(examples_dir, "NotoSansOriya.ttc"), ttc)
      entries = collection.send(:detect_paths, [ttc])
      expect(entries.map(&:collection_index).sort).to eq([0, 1])
      expect(entries.first.postscript_name).to be_a(String)
      expect(entries.first.postscript_name).not_to be_empty
      expect(entries.first.kind).to eq("truetype")
      FileUtils.remove_entry(dir)
    end
  end

  describe "stale v4 index rebuild" do
    include_context "fresh home"

    let(:vf_path) do
      File.expand_path("../fixtures/fonts/MonaSansVF/MonaSansMonoVF[wght].ttf",
                       __dir__)
    end

    def index
      Fontist::Indexes::FontistIndex.instance
    end

    before do
      FileUtils.cp(vf_path, File.join(temp_dir, "MonaSansMonoVF[wght].ttf"))
      allow(Fontist).to receive(:fonts_path).and_return(Pathname.new(temp_dir))
      Fontist::Indexes::FontistIndex.reset_cache
    end

    after { Fontist::Indexes::FontistIndex.reset_cache }

    it "rebuilds a persisted v4 index once and warns" do
      index.rebuild
      expect(index.fonts.map(&:kind).uniq).to eq(["variable"])
      expect(index.fonts.map(&:weight)).to include(700)
      metadata_path = index.collection.metadata_path.to_s
      metadata = YAML.load_file(metadata_path)
      expect(metadata["format_version"]).to eq(5)
      metadata["format_version"] = 4
      File.write(metadata_path, YAML.dump(metadata))
      Fontist::Indexes::FontistIndex.reset_cache

      allow(Fontist.ui).to receive(:warn)
      allow(Fontist.ui).to receive(:say)
      healed = Fontist::Indexes::FontistIndex.instance
      expect(healed.find("Mona Sans Mono VF", "Bold")).not_to be_nil
      expect(Fontist.ui).to have_received(:warn)
        .with(/Font index format changed \(v4 -> v5\)/)
    end
  end

  describe "kernel wire traits" do
    it "carries optional face traits through located_row and wire_located" do
      entry = Fontist::SystemIndexFont.new(
        path: "/fonts/Kepler-Bold.otf", full_name: "Kepler Std Bold",
        family_name: "Kepler Std", subfamily: "Bold Display",
        preferred_family_name: "Kepler Std",
        preferred_subfamily_name: "Bold Display",
        format: "otf", postscript_name: "KeplerStd-Bold",
        wws_family_name: "Kepler Std Display", wws_subfamily_name: "Bold",
        family_aliases: ["Kepler Std Legacy"], kind: "opentype",
        font_class: "serif", group: "western", weight: 700, italic: false,
        axis_facts: [Fontist::VariationAxis.new(tag: "wght", name: "Weight",
                                                min: 100.0, default: 400.0,
                                                max: 900.0)],
      )
      row = Fontist::KernelSurface.located_row(entry)
      expect(row[:postscript_name]).to eq("KeplerStd-Bold")
      expect(row[:wws_family_name]).to eq("Kepler Std Display")
      expect(row[:family_aliases]).to eq(["Kepler Std Legacy"])
      expect(row[:weight]).to eq(700)
      expect(row[:italic]).to be(false)

      wire = Fontist::KernelSurface.wire_located(row)
      expect(wire["postscript_name"]).to eq("KeplerStd-Bold")
      expect(wire["family_aliases"]).to eq(["Kepler Std Legacy"])
      round = Fontist::KernelSurface.unwire_located(wire)
      expect(round[:wws_family_name]).to eq("Kepler Std Display")
      expect(round[:axis_facts].first[:tag]).to eq("wght")
      expect(round[:weight]).to eq(700)
    end

    it "omits unset traits from the wire shape so older payloads are unchanged" do
      row = {
        path: "/a.ttf", full_name: "A Regular", family_name: "A",
        type: "Regular", preferred_family_name: nil,
        preferred_subfamily_name: nil, collection_index: nil,
        variable_font: false, variable_axes: [], format: "ttf",
      }
      wire = Fontist::KernelSurface.wire_located(row)
      expect(wire.keys).to eq(%w[path full_name family_name type
                                 preferred_family_name preferred_subfamily_name
                                 collection_index variable_font variable_axes
                                 format])
    end
  end
end
