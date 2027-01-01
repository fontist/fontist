# frozen_string_literal: true

require "spec_helper"

RSpec.describe Fontist::ScopedFonts do
  def row(**overrides)
    base = {
      path: "/fonts/row.ttf",
      full_name: "Row Regular",
      family_name: "Row",
      type: "Regular",
      preferred_family_name: nil,
      preferred_subfamily_name: nil,
      collection_index: nil,
      variable_font: false,
      variable_axes: [],
      format: "ttf",
    }
    base.merge(overrides)
  end

  def arial_faces
    [
      row(path: "/fonts/Arial-Regular.ttf", family_name: "Arial",
          full_name: "Arial Regular", weight: 400, italic: false,
          postscript_name: "ArialMT"),
      row(path: "/fonts/Arial-Bold.ttf", family_name: "Arial", type: "Bold",
          full_name: "Arial Bold", weight: 700, italic: false),
      row(path: "/fonts/Arial-Italic.ttf", family_name: "Arial",
          type: "Italic", full_name: "Arial Italic", weight: 400,
          italic: true),
      row(path: "/fonts/Arial-BoldItalic.ttf", family_name: "Arial",
          type: "Bold Italic", full_name: "Arial Bold Italic", weight: 700,
          italic: true),
    ]
  end

  describe "scoped resolution" do
    let(:scope) { described_class.new(faces: arial_faces) }

    it "resolves an exact style without substitution flags" do
      resolution = scope.face("Arial", "Bold")
      expect(resolution).to be_a(Fontist::FaceResolution)
      expect(resolution.face[:path]).to eq("/fonts/Arial-Bold.ttf")
      expect(resolution.exact_family).to be(true)
      expect(resolution.exact_style).to be(true)
      expect(resolution.substituted).to be(false)
      expect(resolution.fallback).to be(false)
      expect(resolution.original_missing).to be(false)
    end

    it "falls back to the nearest weight of the family, flagged as not exact" do
      resolution = scope.face("Arial", "Medium")
      expect(resolution.face[:type]).to eq("Regular")
      expect(resolution.exact_style).to be(false)
      expect(resolution.substituted).to be(false)
    end

    it "never returns another style or family from exact_face" do
      expect(scope.exact_face("Arial", "Bold")[:path])
        .to eq("/fonts/Arial-Bold.ttf")
      expect(scope.exact_face("Arial", "SemiBold")).to be_nil
      expect(scope.exact_face("Missing", "Regular")).to be_nil
    end

    it "reports a substitute without making the original present" do
      scope = described_class.new(
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family_name: "Carlito",
                    full_name: "Carlito Regular")],
      )
      substitute = scope.substitute_family("Calibri")
      expect(substitute).to be_a(Fontist::SubstituteFamily)
      expect(substitute.family).to eq("Carlito")
      expect(substitute.original).to eq("Calibri")
      expect(substitute.original_missing).to be(true)
      expect(scope.has_family?("Calibri")).to be(false)

      resolution = scope.face("Calibri", "Regular")
      expect(resolution.face[:family_name]).to eq("Carlito")
      expect(resolution.substituted).to be(true)
      expect(resolution.original_missing).to be(true)
      expect(resolution.fallback).to be(false)
      expect(resolution.exact_family).to be(false)
    end

    it "reports the fallback face instead of substituting silently" do
      scope = described_class.new(
        faces: [row(path: "/fonts/Inter-Regular.ttf", family_name: "Inter",
                    full_name: "Inter Regular")],
      )
      resolution = scope.face("No Such Font", "Regular")
      expect(resolution.fallback).to be(true)
      expect(resolution.original_missing).to be(true)
      expect(resolution.face[:path]).to eq("/fonts/Inter-Regular.ttf")
    end

    it "returns the last-resort face for an empty catalog" do
      resolution = described_class.new.face("Anything", "Bold")
      expect(resolution.face[:family_name]).to eq("Source Sans 3")
      expect(resolution.face[:path]).to eq("")
      expect(resolution.fallback).to be(true)
    end

    it "prefers document-local faces and joins their styles with the catalog" do
      own = [row(path: "/doc/Arial-Regular.ttf", family_name: "Arial",
                 full_name: "Arial Regular", weight: 400, italic: false)]
      scope = described_class.new(own: own, faces: arial_faces)
      expect(scope.face("Arial", "Regular").face[:path])
        .to eq("/doc/Arial-Regular.ttf")
      expect(scope.face("Arial", "Bold").face[:path])
        .to eq("/fonts/Arial-Bold.ttf")
    end

    it "resolves aliases and WWS names" do
      faces = [
        row(path: "/fonts/Carlito-Regular.ttf", family_name: "Carlito",
            full_name: "Carlito Regular", family_aliases: ["Calibri"]),
        row(path: "/fonts/Kepler-BoldDisplay.otf", family_name: "Kepler Std",
            type: "Bold Display", full_name: "Kepler Std Bold Display",
            preferred_family_name: "Kepler Std",
            preferred_subfamily_name: "Bold Display",
            wws_family_name: "Kepler Std Display",
            wws_subfamily_name: "Bold", weight: 700, italic: false,
            format: "otf"),
      ]
      scope = described_class.new(faces: faces)
      expect(scope.canonical_family("Calibri")).to eq("Carlito")
      expect(scope.canonical_family("Kepler Std Display"))
        .to eq("Kepler Std Display")
      expect(scope.has_family?("Kepler Std Display")).to be(true)
      expect(scope.exact_face("Kepler Std Display", "Bold")[:path])
        .to eq("/fonts/Kepler-BoldDisplay.otf")
      expect(scope.styles("Kepler Std Display")).to eq(["Bold"])
    end

    it "resolves linked styles and style traits" do
      expect(scope.linked_style("Arial", "Italic", bold: true))
        .to eq("Bold Italic")
      expect(scope.linked_style("Arial", "Bold Italic", bold: false))
        .to eq("Italic")
      expect(scope.traits_of("Arial", "Bold")).to eq([700.0, false])
      expect(scope.traits_of("Arial", "Italic")).to eq([400.0, true])
    end

    it "exposes variable axes" do
      faces = [
        row(path: "/fonts/VarFamily[wght].ttf", family_name: "Var Family",
            full_name: "Var Family Regular", variable_font: true,
            variable_axes: ["wght"], weight: 400, italic: false,
            axis_facts: [{ tag: "wght", name: "Weight", min: 100.0,
                           default: 400.0, max: 900.0 }]),
      ]
      scope = described_class.new(faces: faces)
      axes = scope.axes("Var Family", "Regular")
      expect(axes.first).to be_a(Fontist::FaceAxis)
      expect(axes.first.tag).to eq("wght")
      expect(axes.first.min).to eq(100.0)
      expect(scope.has_style?("Var Family", "Regular {wght:650}")).to be(true)
      expect(scope.exact_face("Var Family", "Regular {wght:650}"))
        .not_to be_nil
    end

    it "lists families and family infos" do
      faces = [
        row(path: "/fonts/Inter-Regular.ttf", family_name: "Inter",
            full_name: "Inter Regular"),
        row(path: "/fonts/NotoSerifJP-Regular.otf", family_name: "Noto Serif JP",
            full_name: "Noto Serif JP Regular", format: "otf",
            group: "japanese", native_name: "Noto Serif JP"),
        row(path: "/fonts/inter-bold.ttf", family_name: "inter", type: "Bold",
            full_name: "inter Bold"),
      ]
      scope = described_class.new(faces: faces)
      expect(scope.families).to eq(["Inter", "Noto Serif JP"])
      infos = scope.family_infos
      expect(infos.map(&:family)).to eq(["Inter", "Noto Serif JP"])
      expect(infos.first.group).to eq("western")
      expect(infos.last.group).to eq("japanese")
      expect(infos.last.native).to eq("Noto Serif JP")
    end

    it "resolves PostScript names case-insensitively" do
      expect(scope.postscript_face("arialmt")).to eq(["Arial", "Regular"])
      expect(scope.postscript_face("NoSuch-Regular")).to be_nil
    end
  end

  describe "fallback and replacement policy" do
    let(:faces) do
      [
        row(path: "/fonts/Inter-Regular.ttf", family_name: "Inter",
            full_name: "Inter Regular"),
        row(path: "/fonts/SourceSans3-Regular.ttf", family_name: "Source Sans 3",
            full_name: "Source Sans 3 Regular"),
        row(path: "/fonts/NotoSerifJP-Regular.ttf", family_name: "Noto Serif JP",
            full_name: "Noto Serif JP Regular"),
      ]
    end
    let(:coverage) do
      [
        ["/fonts/Inter-Regular.ttf", nil, [[0x41, 0x5A]]],
        ["/fonts/SourceSans3-Regular.ttf", nil, [[0x41, 0x5A], [0x2500, 0x257F]]],
        ["/fonts/NotoSerifJP-Regular.ttf", nil, [[0x3040, 0x30FF], [0x4E00, 0x9FFF]]],
      ]
    end

    it "follows the CJK chain before the loaded fallback" do
      scope = described_class.new(faces: faces)
      found = scope.fallback_for("あ", exclude: ["/fonts/Inter-Regular.ttf", nil],
                                       coverage: coverage)
      expect(found[:family_name]).to eq("Noto Serif JP")
    end

    it "prefers the fallback family in the loaded fallback order" do
      scope = described_class.new(faces: faces)
      found = scope.fallback_for("─", exclude: ["/fonts/Inter-Regular.ttf", nil],
                                       coverage: coverage)
      expect(found[:family_name]).to eq("Source Sans 3")
      expect(scope.fallback_for("─",
                                exclude: ["/fonts/SourceSans3-Regular.ttf", nil],
                                coverage: coverage)).to be_nil
    end

    it "scores replacement faces by coverage" do
      scope = described_class.new(faces: faces)
      replacement = scope.replacement_face(
        "Missing", "Regular", "─", coverage: coverage
      )
      expect(replacement[:family_name]).to eq("Source Sans 3")
    end
  end

  describe "generic families and discovery" do
    it "resolves a generic family through the platform list" do
      faces = [row(path: "/fonts/Helvetica.ttc", family_name: "Helvetica",
                   full_name: "Helvetica Regular")]
      scope = described_class.new(faces: faces)
      expect(scope.generic_family("sans-serif", os: "macos")).to eq("Helvetica")
      expect(scope.generic_family("serif", os: "unix")).to be_nil
      expect(scope.metric_family_candidates("Calibri")).to eq(["Carlito"])
    end

    it "returns the font folders for an explicit env" do
      result = described_class.font_dirs(
        os: "windows", windir: "C:/Windows",
        local_app_data: "C:/Users/u/AppData/Local"
      )
      expect(result["font_dirs"]).to include("C:/Windows/Fonts")
      expect(described_class.font_dirs(os: "none")["font_dirs"]).to eq([])
    end
  end

  describe "determinism" do
    it "answers identically for the same inputs across calls and instances" do
      one = described_class.new(faces: arial_faces)
      two = described_class.new(faces: arial_faces)
      first = one.face("Arial", "SemiBold")
      expect(two.face("Arial", "SemiBold")).to eq(first)
      expect(one.face("Arial", "SemiBold")).to eq(first)
      expect(one.families).to eq(two.families)
    end

    it "accepts SystemIndexFont instances as rows" do
      entry = Fontist::SystemIndexFont.new(
        path: "/fonts/Local-Regular.ttf", full_name: "Local Regular",
        family_name: "Local", subfamily: "Regular", weight: 400,
        italic: false, postscript_name: "Local-Regular",
      )
      scope = described_class.new(faces: [entry])
      expect(scope.has_family?("Local")).to be(true)
      expect(scope.postscript_face("local-regular")).to eq(["Local", "Regular"])
    end
  end
end
