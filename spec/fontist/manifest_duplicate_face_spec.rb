# frozen_string_literal: true

require "spec_helper"
require "fontisan"

# fontist/fontist#714: when several installed faces compete for the same
# [style label, weight] cut, prefer the face declared by the selected formula
# (font/source_font filename or post_script_name) instead of path order, and
# warn about the skipped duplicate. The fixtures are real font files scanned
# through the font indexes.
RSpec.describe "Manifest duplicate face preference" do
  def stix_source
    File.join("spec", "fixtures", "fonts", "STIX2Math.otf")
  end

  def stix_postscript
    "STIXTwoMath"
  end

  def write_font(name, postscript: nil)
    path = Fontist.fonts_path.join("stix", name)
    FileUtils.mkdir_p(File.dirname(path))
    if postscript
      write_patched_font(stix_source, path, postscript)
    else
      FileUtils.cp(stix_source, path)
    end
    path.to_s
  end

  # Copies STIX2Math.otf with its PostScript name (name ID 6) replaced by a
  # different value of equal byte length, so the real scan records a distinct
  # face.
  def write_patched_font(source, destination, postscript)
    Fontisan::FontWriter.write_to_file(
      patched_tables(source, postscript), destination.to_s
    )
  end

  def patched_tables(source, postscript)
    verify_postscript_length!(postscript)
    tables = Fontisan::FontLoader.load(source).table_data.dup
    tables["name"] = patched_name_table(tables.fetch("name"), postscript)
    tables
  end

  def verify_postscript_length!(postscript)
    expected = stix_postscript.bytesize
    return if postscript.bytesize == expected

    raise ArgumentError, "PostScript name must be #{expected} bytes"
  end

  def patched_name_table(name_table, postscript)
    original = stix_postscript
    name_table.b
      .gsub(original.b, postscript.b)
      .gsub(original.encode("UTF-16BE").b,
            postscript.encode("UTF-16BE").b)
  end

  def write_formula(filename, yaml)
    FileUtils.mkdir_p(Fontist.formulas_path)
    File.write(Fontist.formulas_path.join(filename), yaml)
    Fontist::Index.rebuild
  end

  def write_stix_formula(font:, post_script_name:)
    write_formula("stix.yml", <<~YAML)
      ---
      schema_version: 5
      name: STIX Two Math
      resources:
        STIX_Two.zip:
          urls:
          - https://example.invalid/STIX_Two.zip
          file_size: 100
          format: otf
      fonts:
      - name: STIX Two Math
        styles:
        - family_name: STIX Two Math
          type: Regular
          full_name: STIX Two Math Regular
          post_script_name: #{post_script_name}
          version: 2.13 b171
          font: #{font}
    YAML
  end

  def write_ttc_copy(name)
    path = Fontist.fonts_path.join("noto", name)
    FileUtils.mkdir_p(File.dirname(path))
    FileUtils.cp(File.join("spec", "examples", "fonts", "NotoSansOriya.ttc"),
                 path)
    path.to_s
  end

  def rebuild_font_index
    Fontist::Indexes::FontistIndex.instance.rebuild
  end

  def regular_cut_paths(font: nil)
    (font || Fontist::ManifestFont.new(name: "STIX Two Math"))
      .group_paths(locations: true).fetch(["Regular", 400])["paths"]
  end

  def write_competing_stix_faces
    [write_font("STIX2Math.otf"),
     write_font("STIXTwoMath-Regular.otf", postscript: "STIXTwoMoth")]
  end

  def duplicate_warning_regex(selected, skipped, family: "STIX Two Math")
    /Duplicate font faces for '#{family}' Regular \(weight 400\): \
using #{Regexp.escape(selected)}; skipping #{Regexp.escape(skipped)}/
  end

  it "prefers the formula's font file over the older path-first duplicate" do
    fresh_fonts_and_formulas do
      legacy, preferred = write_competing_stix_faces
      write_stix_formula(font: "STIXTwoMath-Regular.otf",
                         post_script_name: "STIXTwoMath-Regular")
      rebuild_font_index

      paths = nil
      expect do
        paths = regular_cut_paths
      end.to output(duplicate_warning_regex(preferred, legacy)).to_stdout

      expect(paths).to eq([preferred])
    end
  end

  it "prefers the formula's post_script_name in manifest locations" do
    fresh_fonts_and_formulas do
      legacy, preferred = write_competing_stix_faces
      write_stix_formula(font: "STIXTwoMath-Regular-Source.otf",
                         post_script_name: "STIXTwoMoth")
      rebuild_font_index

      response = nil
      expect do
        response = Fontist::Manifest.from_hash(
          { "STIX Two Math" => ["Regular"] }, locations: true
        )
      end.to output(duplicate_warning_regex(preferred, legacy)).to_stdout

      expect(response.to_hash["STIX Two Math"]["Regular"]["paths"])
        .to eq([preferred])
    end
  end

  it "keeps a lone candidate and emits no duplicate warning" do
    fresh_fonts_and_formulas do
      only = write_font("STIX2Math.otf")
      write_stix_formula(font: "STIXTwoMath-Regular.otf",
                         post_script_name: "STIXTwoMath-Regular")
      rebuild_font_index

      paths = nil
      expect do
        paths = regular_cut_paths
      end.not_to output(/Duplicate/).to_stdout

      expect(paths).to eq([only])
    end
  end

  it "keeps path order and still warns when no formula declares the face" do
    fresh_fonts_and_formulas do
      legacy, preferred = write_competing_stix_faces
      write_stix_formula(font: "Unrelated-Regular.otf",
                         post_script_name: "Unrelated-Regular")
      rebuild_font_index

      paths = nil
      expect do
        paths = regular_cut_paths
      end.to output(duplicate_warning_regex(legacy, preferred)).to_stdout

      expect(paths).to eq([legacy])
    end
  end

  it "prefers a face matching the formula collection's source_font" do
    fresh_fonts_and_formulas do
      legacy = write_ttc_copy("NotoSansOriya-legacy.ttc")
      preferred = write_ttc_copy("NotoSansOriya-source.ttc")
      write_formula("noto_sans_oriya.yml", <<~YAML)
        ---
        schema_version: 5
        name: Noto Sans Oriya
        resources:
          noto.zip:
            urls:
            - https://example.invalid/noto.zip
            file_size: 100
            format: ttc
        font_collections:
        - filename: NotoSansOriya.ttc
          source_filename: NotoSansOriya-source.ttc
          fonts:
          - name: Noto Sans Oriya
            styles:
            - family_name: Noto Sans Oriya
              type: Regular
              full_name: Noto Sans Oriya Regular
              post_script_name: NotoSansOriya-Regular
      YAML
      rebuild_font_index

      paths = nil
      expect do
        paths = Fontist::ManifestFont.new(
          name: "Noto Sans Oriya", styles: ["Regular"],
        ).group_paths(locations: true).fetch(["Regular", 400])["paths"]
      end.to output(
        duplicate_warning_regex("#{preferred}#0", "#{legacy}#0",
                                family: "Noto Sans Oriya"),
      ).to_stdout

      expect(paths).to eq([preferred])
    end
  end

  it "falls back to path order when formula selection cannot be resolved" do
    fresh_fonts_and_formulas do
      legacy, = write_competing_stix_faces
      write_stix_formula(font: "STIXTwoMath-Regular.otf",
                         post_script_name: "STIXTwoMath-Regular")
      rebuild_font_index

      response = nil
      expect do
        response = Fontist::Manifest.from_hash(
          { "STIX Two Math" => {
            styles: ["Regular"], format: "woff2", variable: true
          } },
          locations: true,
        )
      end.to output(/Duplicate font faces/).to_stdout

      expect(response.to_hash["STIX Two Math"]["Regular"]["paths"])
        .to eq([legacy])
    end
  end
end
