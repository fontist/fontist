# frozen_string_literal: true

# Inputs of the product-kernel conformance corpus. The expected answers are
# generated from the Ruby reference tier into
# spec/fixtures/conformance/goldens.json by
# script/generate_conformance_goldens.rb; the conformance spec runs every
# available tier (ruby, native, ffi) over these same inputs.
module ConformanceCorpus
  ABI_DIR = File.expand_path("../..", __dir__)
  FORMULAS_DIR = File.join(ABI_DIR, "spec", "fixtures", "conformance", "formulas")
  GOLDENS_PATH = File.join(ABI_DIR, "spec", "fixtures", "conformance", "goldens.json")

  OVERPASS = "spec/examples/fonts/overpass-regular.otf"
  OVERPASS_MONO = "spec/examples/fonts/overpass-mono-regular.otf"
  LATO_HEAVY = "spec/examples/fonts/Lato-Heavy.ttf"
  ORIYA_TTC = "spec/examples/fonts/NotoSansOriya.ttc"
  TIMES_TTC = "spec/examples/fonts/Times.ttc"
  DEJAVU = "spec/fixtures/fonts/DejaVuSerif.ttf"
  OVERPASS_BOLD = "spec/fixtures/fonts/overpass-bold.otf"
  MONA_VF = "spec/fixtures/fonts/MonaSansVF/MonaSansMonoVF[wght].ttf"
  CORRUPT = "spec/fixtures/fonts/corrupt/Rupali_0.72.ttf"

  SPEC_DEFAULTS = {
    format: nil,
    variable_axes: nil,
    prefer_variable: false,
    variable: nil,
    all_variants: false,
    prefer_format: nil,
    transcode_path: nil,
    keep_original: true,
    collection_index: nil,
    subset_unicodes: nil,
    subset_text: nil,
    instance: nil,
    weights: [],
    fallback_to_original: false,
  }.freeze

  module_function

  def formulas
    Dir[File.join(FORMULAS_DIR, "**/*.yml")].sort.map do |path|
      [path.delete_prefix("#{FORMULAS_DIR}/"), File.read(path)]
    end
  end

  def row(path:, family:, type:, full_name: nil, preferred_family: nil,
          preferred_subfamily: nil, variable: false, collection_index: nil,
          format: "ttf", variable_axes: [], **traits)
    base = {
      path: path,
      full_name: full_name || "#{family} #{type}",
      family_name: family,
      type: type,
      preferred_family_name: preferred_family,
      preferred_subfamily_name: preferred_subfamily,
      collection_index: collection_index,
      variable_font: variable,
      variable_axes: variable_axes,
      format: format,
    }
    traits.each { |key, value| base[key] = value unless value.nil? }
    base
  end

  def spec(overrides = {})
    Fontist::FormatSpec.new(SPEC_DEFAULTS.merge(overrides))
  end

  def file_weight_cases
    [
      [OVERPASS, nil],
      [OVERPASS_BOLD, nil],
      [DEJAVU, nil],
      [LATO_HEAVY, nil],
      [MONA_VF, nil],
      [ORIYA_TTC, 0],
      [ORIYA_TTC, 1],
      [ORIYA_TTC, 2],
      [TIMES_TTC, 0],
      [TIMES_TTC, 1],
      [CORRUPT, nil],
      ["/nonexistent/NoSuchFont.ttf", nil],
      ["", nil],
    ]
  end

  def weights_for_cases
    [
      {
        name: "static and variable of one label",
        family: "Overpass",
        located: [
          row(path: OVERPASS, family: "Overpass", type: "Regular", format: "otf"),
          row(path: MONA_VF, family: "Overpass", type: "Regular", variable: true),
        ],
        declared: [],
      },
      {
        name: "declared weight overrides the file",
        family: "Overpass",
        located: [
          row(path: OVERPASS, family: "Overpass", type: "Regular", format: "otf"),
        ],
        declared: [["overpass", "regular", 450]],
      },
      {
        name: "folded named-instance cut",
        family: "Nacelle",
        located: [
          row(path: "/nonexistent/Nacelle-Regular.otf", family: "Nacelle",
              type: "Regular"),
          row(path: "/nonexistent/Nacelle-SemiBold.otf",
              family: "Nacelle SemiBold", type: "Regular",
              preferred_family: "Nacelle", preferred_subfamily: "SemiBold"),
        ],
        declared: [["nacelle", "regular", 400],
                   ["nacelle semibold", "regular", 600]],
      },
      {
        name: "width-combined sibling family",
        family: "Noto Sans Condensed",
        located: [
          row(path: "/nonexistent/NotoSans-CondensedLight.ttf",
              family: "Noto Sans Condensed Light", type: "Regular",
              preferred_family: "Noto Sans",
              preferred_subfamily: "Condensed Light"),
        ],
        declared: [],
      },
      {
        name: "collection faces read per-face OS/2",
        family: "Noto Sans Oriya",
        located: [
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Regular",
              collection_index: 0),
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Bold",
              collection_index: 1),
        ],
        declared: [],
      },
      {
        name: "uninstalled family",
        family: "No Such Family",
        located: [row(path: OVERPASS, family: "Overpass", type: "Regular")],
        declared: [],
      },
    ]
  end

  def manifest_cases
    base = [
      row(path: OVERPASS, family: "Inter", type: "Regular", format: "otf"),
      row(path: MONA_VF, family: "Inter", type: "Regular", variable: true),
      row(path: LATO_HEAVY, family: "Inter", type: "Italic", variable: true),
    ]
    [
      {
        name: "static default per label",
        family: "Inter",
        styles: [],
        located: base,
        spec: {},
      },
      {
        name: "variable request",
        family: "Inter",
        styles: [],
        located: base,
        spec: { variable: true },
      },
      {
        name: "all variants",
        family: "Inter",
        styles: [],
        located: base,
        spec: { all_variants: true },
      },
      {
        name: "collection faces per weight",
        family: "Noto Sans Oriya",
        styles: [],
        located: [
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Regular",
              collection_index: 0),
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Bold",
              collection_index: 1),
        ],
        spec: {},
      },
      {
        name: "collection faces narrowed to one style",
        family: "Noto Sans Oriya",
        styles: ["Bold"],
        located: [
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Regular",
              collection_index: 0),
          row(path: ORIYA_TTC, family: "Noto Sans Oriya", type: "Bold",
              collection_index: 1),
        ],
        spec: {},
      },
      {
        name: "folded named-instance cut",
        family: "Inter",
        styles: [],
        located: [
          row(path: OVERPASS, family: "Inter", type: "Regular", format: "otf"),
          row(path: LATO_HEAVY, family: "Inter Heavy", type: "Regular",
              preferred_family: "Inter", preferred_subfamily: "Heavy"),
        ],
        spec: {},
      },
      {
        name: "width-combined sibling family",
        family: "Noto Sans Condensed",
        styles: [],
        located: [
          row(path: "/nonexistent/NotoSans-CondensedLight.ttf",
              family: "Noto Sans Condensed Light", type: "Regular",
              preferred_family: "Noto Sans",
              preferred_subfamily: "Condensed Light"),
        ],
        spec: {},
      },
      {
        name: "width token does not join a plain family",
        family: "Noto Sans",
        styles: [],
        located: [
          row(path: "/nonexistent/NotoSans-CondensedLight.ttf",
              family: "Noto Sans Condensed Light", type: "Regular",
              preferred_family: "Noto Sans",
              preferred_subfamily: "Condensed Light"),
        ],
        spec: {},
      },
      {
        name: "missing style returns empty",
        family: "Inter",
        styles: ["No Such Style"],
        located: base,
        spec: {},
      },
    ]
  end

  NAMED_FORMULA = <<~YAML
    ---
    name: source_sans_3
    schema_version: 5
    fonts:
    - name: Source Sans 3
      styles:
      - family_name: Source Sans 3
        type: Regular
        font: SourceSans3-Regular.ttf
        source_font: regular.ttf
        weight: 400
        variable_font: false
    - name: Source Sans 3 SemiBold
      styles:
      - family_name: Source Sans 3 SemiBold
        type: Regular
        font: SourceSans3-SemiBold.ttf
        source_font: semibold.ttf
        weight: 600
        variable_font: false
  YAML

  WIDTH_FORMULA = <<~YAML
    ---
    name: noto_sans_ext
    schema_version: 5
    fonts:
    - name: Noto Sans Condensed
      styles:
      - family_name: Noto Sans Condensed
        type: Regular
        font: NotoSans-Condensed.ttf
        source_font: condensed.ttf
    - name: Noto Sans Condensed Light
      styles:
      - family_name: Noto Sans Condensed Light
        type: Regular
        font: NotoSans-CondensedLight.ttf
        source_font: condensed-light.ttf
  YAML

  VARIABLE_FORMULA = <<~YAML
    ---
    name: work_sans
    schema_version: 5
    fonts:
    - name: Work Sans
      styles:
      - family_name: Work Sans
        type: Regular
        font: WorkSans-Regular.ttf
        source_font: regular.ttf
        variable_font: false
      - family_name: Work Sans
        type: Regular
        font: WorkSans[wght].ttf
        variable_font: true
        variable_axes: [wght]
      - family_name: Work Sans
        type: Italic
        font: WorkSans-Italic[wght].ttf
        variable_font: true
        variable_axes: [wght]
  YAML

  COLLECTION_FORMULA = <<~YAML
    ---
    name: pack
    schema_version: 5
    fonts: []
    font_collections:
    - filename: Pack.ttc
      source_filename: pack.zip
      fonts:
      - name: Pack Light
        styles:
        - family_name: Pack Light
          type: Regular
          weight: 300
          font: ignored.ttf
  YAML

  # ManifestFont's two kernel calls: select_located over a style-filtered
  # pool, and group_paths over the selected entries.
  def manifest_select_cases
    manifest_cases.map do |c|
      { name: c[:name], located: c[:located], spec: c[:spec] }
    end
  end

  def plan_install_cases
    [
      { name: "named instance families", formula: NAMED_FORMULA,
        family: "Source Sans 3", requested: [400, 600], present: [] },
      { name: "present weight already installed", formula: NAMED_FORMULA,
        family: "Source Sans 3", requested: [400, 600], present: [400] },
      { name: "unreachable weight", formula: NAMED_FORMULA,
        family: "Source Sans 3", requested: [650], present: [] },
      { name: "width combined sibling", formula: WIDTH_FORMULA,
        family: "Noto Sans Condensed", requested: [300], present: [] },
      { name: "width token not a plain family request", formula: WIDTH_FORMULA,
        family: "Noto Sans", requested: [300], present: [] },
      { name: "variable instancing requests", formula: VARIABLE_FORMULA,
        family: "Work Sans", requested: [400, 600], present: [] },
      { name: "variable instancing skips present", formula: VARIABLE_FORMULA,
        family: "Work Sans", requested: [400, 600], present: [400] },
      { name: "collection styles carry the collection file",
        formula: COLLECTION_FORMULA, family: "Pack", requested: [300],
        present: [] },
      { name: "empty request", formula: NAMED_FORMULA,
        family: "Source Sans 3", requested: [], present: [] },
    ]
  end

  def format_spec_cases
    [
      ["defaults", {}],
      ["explicit variable wins over prefer_variable",
       { variable: true, prefer_variable: true }],
      ["explicit static wins over prefer_variable",
       { static: true, prefer_variable: true }],
      ["prefer_variable with axes string",
       { prefer_variable: true, variable_axes: "wght, wdth" }],
      ["axes list", { variable_axes: ["wght"] }],
      ["empty axes list", { variable_axes: [] }],
      ["empty axes string", { variable_axes: "" }],
      ["full option bag",
       { format: "woff2", both: true, keep_original: false,
         weights: [400, 600], subset_text: "ab", instance: "wght=300",
         collection_index: 2, fallback_to_original: true }],
    ]
  end

  def instance_coordinate_cases
    [
      "wght=300,wdth=90",
      "wght=300,wght=600",
      "",
      "wght",
      "wght=abc",
      "wg=300",
    ]
  end

  # ---- discovery and scoped resolution / fallback policy (fontist#706) ---- #

  def arial_faces
    [
      row(path: "/fonts/Arial-Regular.ttf", family: "Arial", type: "Regular",
          weight: 400, italic: false, postscript_name: "ArialMT"),
      row(path: "/fonts/Arial-Bold.ttf", family: "Arial", type: "Bold",
          weight: 700, italic: false),
      row(path: "/fonts/Arial-Italic.ttf", family: "Arial", type: "Italic",
          weight: 400, italic: true),
      row(path: "/fonts/Arial-BoldItalic.ttf", family: "Arial",
          type: "Bold Italic", weight: 700, italic: true),
      row(path: "/fonts/Arial-Black.ttf", family: "Arial", type: "Black",
          weight: 900, italic: false),
    ]
  end

  def wws_faces
    [
      row(path: "/fonts/Kepler-RegularDisplay.otf", family: "Kepler Std",
          type: "Regular Display", preferred_family: "Kepler Std",
          preferred_subfamily: "Regular Display",
          wws_family_name: "Kepler Std Display", wws_subfamily_name: "Regular",
          weight: 400, italic: false, format: "otf"),
      row(path: "/fonts/Kepler-BoldDisplay.otf", family: "Kepler Std",
          type: "Bold Display", preferred_family: "Kepler Std",
          preferred_subfamily: "Bold Display",
          wws_family_name: "Kepler Std Display", wws_subfamily_name: "Bold",
          weight: 700, italic: false, format: "otf"),
    ]
  end

  def variable_faces
    [
      row(path: "/fonts/VarFamily[wght].ttf", family: "Var Family",
          type: "Regular", variable: true, variable_axes: ["wght"],
          weight: 400, italic: false,
          axis_facts: [{ tag: "wght", name: "Weight", min: 100.0,
                         default: 400.0, max: 900.0 }]),
      row(path: "/fonts/Kepler-LightDisplay.otf", family: "Kepler Std",
          type: "Light Display", preferred_family: "Kepler Std",
          preferred_subfamily: "Light Display",
          wws_family_name: "Kepler Std Display", wws_subfamily_name: "Light",
          variable: true, variable_axes: ["opsz"], weight: 300,
          italic: false, format: "otf",
          axis_facts: [{ tag: "opsz", name: "Optical Size", min: 6.0,
                         default: 12.0, max: 72.0 }]),
      row(path: "/fonts/StaticFamily.ttf", family: "Static Family",
          type: "Regular", weight: 400, italic: false),
    ]
  end

  def replacement_faces
    [
      row(path: "/fonts/SourceSans3-Regular.ttf", family: "Source Sans 3",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/SourceSerif4-Regular.ttf", family: "Source Serif 4",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/Amiri-Regular.ttf", family: "Amiri", type: "Regular",
          weight: 400, italic: false),
      row(path: "/fonts/SongtiSC-Regular.ttf", family: "Songti SC",
          type: "Regular", weight: 400, italic: false),
    ]
  end

  def replacement_coverage
    [
      ["/fonts/SourceSans3-Regular.ttf", nil, [[0x41, 0x41]]],
      ["/fonts/SourceSerif4-Regular.ttf", nil, [[0x41, 0x43]]],
      ["/fonts/Amiri-Regular.ttf", nil, [[0x0627, 0x0628]]],
      ["/fonts/SongtiSC-Regular.ttf", nil, [[0x5B57, 0x5B57]]],
    ]
  end

  def fallback_faces
    [
      row(path: "/fonts/Inter-Regular.ttf", family: "Inter",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/SourceSans3-Regular.ttf", family: "Source Sans 3",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/NotoSerifJP-Regular.ttf", family: "Noto Serif JP",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/SongtiSC-Regular.ttf", family: "Songti SC",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/Batang-Regular.ttf", family: "Batang",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/NotoSansKR-Regular.ttf", family: "Noto Sans KR",
          type: "Regular", weight: 400, italic: false),
      row(path: "/fonts/NotoSansMalayalam-Regular.ttf",
          family: "Noto Sans Malayalam", type: "Regular", weight: 400,
          italic: false),
    ]
  end

  def fallback_coverage
    [
      ["/fonts/Inter-Regular.ttf", nil, [[0x41, 0x5A]]],
      ["/fonts/SourceSans3-Regular.ttf", nil, [[0x41, 0x5A], [0x2500, 0x257F]]],
      ["/fonts/NotoSerifJP-Regular.ttf", nil, [[0x3040, 0x30FF], [0x4E00, 0x9FFF]]],
      ["/fonts/SongtiSC-Regular.ttf", nil, [[0x4E00, 0x9FFF]]],
      ["/fonts/Batang-Regular.ttf", nil, [[0xAC00, 0xD7FF]]],
      ["/fonts/NotoSansKR-Regular.ttf", nil, [[0xAC00, 0xD7FF]]],
      ["/fonts/NotoSansMalayalam-Regular.ttf", nil, [[0x0D00, 0x0D7F]]],
    ]
  end

  def catalog_faces
    [
      row(path: "/fonts/Inter-Regular.ttf", family: "Inter", type: "Regular",
          weight: 400, italic: false, format: "ttf"),
      row(path: "/fonts/NotoSerifJP-Regular.otf", family: "Noto Serif JP",
          type: "Regular", weight: 400, italic: false, format: "otf",
          group: "japanese", native_name: "Noto Serif JP"),
      row(path: "/fonts/inter-bold.ttf", family: "inter", type: "Bold",
          weight: 700, italic: false),
    ]
  end

  def width_faces
    [
      row(path: "/fonts/Demo-Regular.ttf", family: "Demo", type: "Regular",
          weight: 400, italic: false),
      row(path: "/fonts/Demo-Bold.ttf", family: "Demo", type: "Bold",
          weight: 700, italic: false),
      row(path: "/fonts/Demo-CondensedRegular.ttf", family: "Demo",
          type: "Condensed Regular", weight: 400, italic: false),
      row(path: "/fonts/Demo-CondensedBold.ttf", family: "Demo",
          type: "Condensed Bold", weight: 700, italic: false),
    ]
  end

  # Cases for the scoped resolution / fallback policy over synthetic located
  # rows. Each case names its surface-specific inputs in `args` and the row
  # sets (`own`, `faces`, `coverage`).
  def scoped_canonical_cases
    [
      { name: "exact family case-insensitive", family: "arial", faces: arial_faces },
      { name: "wws family", family: "Kepler Std Display", faces: wws_faces },
      { name: "alias family", family: "Calibri",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", family_aliases: ["Calibri"])] },
      { name: "legacy family name", family: "Legacy Sans Black",
        faces: [row(path: "/fonts/LegacySansBlack.ttf",
                    family: "Legacy Sans Black", preferred_family: "Legacy Sans",
                    preferred_subfamily: "Black", type: "Regular")] },
      { name: "alternate suffix is not canonical", family: "Minion Pro (OTF)",
        faces: [row(path: "/fonts/MinionPro-Regular.otf", family: "Minion Pro",
                    type: "Regular", format: "otf")] },
      { name: "missing family", family: "No Such Font", faces: arial_faces },
      { name: "document-local precedence", family: "Shared",
        own: [row(path: "/doc/Shared-Regular.ttf", family: "Shared",
                  type: "Regular", weight: 400, italic: false)],
        faces: [row(path: "/fonts/Other-Regular.ttf", family: "Other",
                    type: "Regular", weight: 400, italic: false)] },
    ]
  end

  def scoped_has_family_cases
    [
      { name: "installed family", family: "Arial", faces: arial_faces },
      { name: "missing family", family: "Calibri", faces: arial_faces },
      { name: "format suffix alternate", family: "Minion Pro (OTF)",
        faces: [row(path: "/fonts/MinionPro-Regular.otf", family: "Minion Pro",
                    type: "Regular", format: "otf")] },
      { name: "indesign prefix alternate", family: "$ID/Arial", faces: arial_faces },
      { name: "wws family", family: "Kepler Std Display", faces: wws_faces },
      { name: "alias family", family: "Calibri",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", family_aliases: ["Calibri"])] },
    ]
  end

  def scoped_has_style_cases
    [
      { name: "installed style", family: "Arial", style: "Bold", faces: arial_faces },
      { name: "bold italic style", family: "Arial", style: "Bold Italic", faces: arial_faces },
      { name: "missing style", family: "Arial", style: "SemiBold", faces: arial_faces },
      { name: "missing family", family: "No Such Font", style: "Regular", faces: arial_faces },
      { name: "style alias", family: "Carlito", style: "Normal",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", style_aliases: ["Normal"])] },
      { name: "wws style", family: "Kepler Std Display", style: "Bold", faces: wws_faces },
      { name: "wws missing style", family: "Kepler Std Display",
        style: "ExtraBold", faces: wws_faces },
      { name: "variable axis style", family: "Var Family",
        style: "Regular {wght:650}", faces: variable_faces },
      { name: "static axis style does not match", family: "Static Family",
        style: "Regular {wght:650}", faces: variable_faces },
      { name: "optical size style", family: "Kepler Std Display",
        style: "Optical Size-37.860 Light", faces: variable_faces },
    ]
  end

  def scoped_face_cases
    [
      { name: "exact style", family: "Arial", style: "Regular", faces: arial_faces },
      { name: "nearest weight semibold to bold", family: "Arial",
        style: "SemiBold", faces: arial_faces },
      { name: "nearest weight medium to regular", family: "Arial",
        style: "Medium", faces: arial_faces },
      { name: "bold italic style", family: "Arial", style: "Bold Italic",
        faces: arial_faces },
      { name: "substitute family", family: "Calibri", style: "Regular",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", weight: 400, italic: false)] },
      { name: "missing family falls to first catalog face", family: "Missing",
        style: "Regular", faces: arial_faces },
      { name: "empty catalog falls to last resort", family: "Missing",
        style: "Regular", faces: [] },
      { name: "alternate name resolves", family: "$ID/Arial", style: "Bold",
        faces: arial_faces },
      { name: "document-local face takes precedence", family: "Arial",
        style: "Regular",
        own: [row(path: "/doc/Arial-Regular.ttf", family: "Arial",
                  type: "Regular", weight: 400, italic: false)],
        faces: arial_faces },
      { name: "document-local styles join shared family", family: "Arial",
        style: "Bold",
        own: [row(path: "/doc/Arial-Regular.ttf", family: "Arial",
                  type: "Regular", weight: 400, italic: false)],
        faces: arial_faces },
      { name: "wws family resolves", family: "Kepler Std Display",
        style: "Bold", faces: wws_faces },
      { name: "variable axis style resolves", family: "Var Family",
        style: "Regular {wght:650}", faces: variable_faces },
      { name: "optical size style resolves", family: "Kepler Std Display",
        style: "Optical Size-37.860 Light", faces: variable_faces },
    ]
  end

  def scoped_exact_face_cases
    [
      { name: "exact style", family: "Arial", style: "Bold", faces: arial_faces },
      { name: "nearest style is not exact", family: "Arial",
        style: "SemiBold", faces: arial_faces },
      { name: "missing family", family: "Calibri", style: "Regular",
        faces: arial_faces },
      { name: "style alias", family: "Carlito", style: "Normal",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", style_aliases: ["Normal"])] },
      { name: "wws style", family: "Kepler Std Display", style: "Bold",
        faces: wws_faces },
      { name: "variable axis style", family: "Var Family",
        style: "Regular {wght:650}", faces: variable_faces },
      { name: "static axis style", family: "Static Family",
        style: "Regular {wght:650}", faces: variable_faces },
    ]
  end

  def scoped_traits_cases
    [
      { name: "bold traits from row", family: "Arial", style: "Bold", faces: arial_faces },
      { name: "italic traits from row", family: "Arial", style: "Italic", faces: arial_faces },
      { name: "name-derived weight", family: "Var Family", style: "Bold",
        faces: variable_faces },
      { name: "name-derived italic", family: "Var Family", style: "Italic",
        faces: variable_faces },
    ]
  end

  def scoped_linked_cases
    [
      { name: "bold from regular", family: "Arial", current: "Regular",
        bold: true, faces: arial_faces },
      { name: "italic from regular", family: "Arial", current: "Regular",
        italic: true, faces: arial_faces },
      { name: "bold from italic", family: "Arial", current: "Italic",
        bold: true, faces: arial_faces },
      { name: "unbold from bold italic", family: "Arial",
        current: "Bold Italic", bold: false, faces: arial_faces },
      { name: "unbold from bold", family: "Arial", current: "Bold",
        bold: false, faces: arial_faces },
      { name: "no toggle keeps style", family: "Arial", current: "Regular",
        faces: arial_faces },
      { name: "keeps width words", family: "Demo", current: "Condensed Regular",
        bold: true, faces: width_faces },
    ]
  end

  def scoped_axes_cases
    [
      { name: "variable face axes", family: "Var Family", style: "Regular",
        faces: variable_faces },
      { name: "static face has no axes", family: "Static Family",
        style: "Regular", faces: variable_faces },
      { name: "missing family resolves to catalog face axes", family: "Missing",
        style: "Regular", faces: arial_faces },
    ]
  end

  def scoped_substitute_cases
    [
      { name: "metric candidate installed", family: "Calibri",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", weight: 400, italic: false)] },
      { name: "original installed has no missing", family: "Carlito",
        faces: [row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
                    type: "Regular", weight: 400, italic: false)] },
      { name: "installed family listed in its own candidates", family: "Arial",
        faces: arial_faces },
      { name: "no candidate falls to fallback family", family: "No Such Font",
        faces: arial_faces },
      { name: "minion substitute", family: "Minion Pro", faces: arial_faces },
    ]
  end

  def scoped_replacement_cases
    [
      { name: "more coverage wins", family: "Missing", style: "Regular",
        characters: "ABC", faces: replacement_faces,
        coverage: replacement_coverage },
      { name: "preferred substitute kept on full coverage", family: "Missing",
        style: "Regular", characters: "A", faces: replacement_faces,
        coverage: replacement_coverage },
      { name: "arabic candidate", family: "Missing", style: "Regular",
        characters: "ع", faces: replacement_faces,
        coverage: replacement_coverage },
      { name: "cjk candidate", family: "Missing", style: "Regular",
        characters: "字", faces: replacement_faces,
        coverage: replacement_coverage },
      { name: "installed family replaced when coverage is poor",
        family: "Source Sans 3", style: "Regular", characters: "ABC",
        faces: replacement_faces, coverage: replacement_coverage },
    ]
  end

  def scoped_fallback_cases
    inter = ["/fonts/Inter-Regular.ttf", nil]
    [
      { name: "kana japanese chain", c: "あ", exclude: inter,
        faces: fallback_faces, coverage: fallback_coverage },
      { name: "ideograph japanese language", c: "語", language: "ja",
        exclude: inter, faces: fallback_faces, coverage: fallback_coverage },
      { name: "ideograph simplified chinese language", c: "语",
        language: "zh-Hans", exclude: inter, faces: fallback_faces,
        coverage: fallback_coverage },
      { name: "hangul serif chain", c: "한", exclude: inter,
        faces: fallback_faces, coverage: fallback_coverage },
      { name: "hangul sans chain", c: "한", exclude: inter,
        prefer_sans: true, faces: fallback_faces,
        coverage: fallback_coverage },
      { name: "malayalam script chain", c: "ക", exclude: inter,
        faces: fallback_faces, coverage: fallback_coverage },
      { name: "loaded fallback prefers fallback family", c: "─",
        exclude: inter, faces: fallback_faces,
        coverage: fallback_coverage },
      { name: "no covering face", c: "─",
        exclude: ["/fonts/SourceSans3-Regular.ttf", nil],
        faces: fallback_faces, coverage: fallback_coverage },
    ]
  end

  def scoped_postscript_cases
    [
      { name: "postscript case-insensitive", name_arg: "arialmt",
        faces: arial_faces },
      { name: "unknown postscript", name_arg: "NoSuch-Regular",
        faces: arial_faces },
    ]
  end

  def scoped_families_cases
    [
      { name: "sorted deduplicated families", faces: catalog_faces },
    ]
  end

  def scoped_family_infos_cases
    [
      { name: "group and native names", faces: catalog_faces },
    ]
  end

  def scoped_styles_cases
    [
      { name: "styles ordered regular first by weight", family: "Arial",
        faces: arial_faces },
      { name: "wws family styles", family: "Kepler Std Display", faces: wws_faces },
      { name: "missing family styles", family: "No Such Font", faces: arial_faces },
    ]
  end

  def generic_family_cases
    [
      { name: "service name first", generic: "sans-serif", os: "unix",
        service: ["Configured Sans"], faces: [
          row(path: "/fonts/ConfiguredSans-Regular.ttf", family: "Configured Sans",
              type: "Regular"),
          row(path: "/fonts/DejaVuSans-Regular.ttf", family: "DejaVu Sans",
              type: "Regular"),
        ] },
      { name: "unix sans list", generic: "sans-serif", os: "unix",
        faces: [
          row(path: "/fonts/NotoSans-Regular.ttf", family: "Noto Sans",
              type: "Regular"),
          row(path: "/fonts/DejaVuSans-Regular.ttf", family: "DejaVu Sans",
              type: "Regular"),
        ] },
      { name: "macos sans list", generic: "sans-serif", os: "macos",
        faces: [
          row(path: "/fonts/NotoSans-Regular.ttf", family: "Noto Sans",
              type: "Regular"),
          row(path: "/fonts/Helvetica.ttc", family: "Helvetica",
              type: "Regular"),
        ] },
      { name: "windows system ui", generic: "system-ui", os: "windows",
        faces: [
          row(path: "/fonts/SegoeUI.ttf", family: "Segoe UI", type: "Regular"),
          row(path: "/fonts/Arial.ttf", family: "Arial", type: "Regular"),
        ] },
      { name: "system ui sans service", generic: "system-ui", os: "windows",
        sans_service: ["Configured Sans"], faces: [
          row(path: "/fonts/ConfiguredSans-Regular.ttf", family: "Configured Sans",
              type: "Regular"),
          row(path: "/fonts/Arial.ttf", family: "Arial", type: "Regular"),
        ] },
      { name: "missing generic family", generic: "serif", os: "unix",
        faces: arial_faces },
      { name: "generic matches alias", generic: "sans-serif", os: "unix",
        faces: [
          row(path: "/fonts/Carlito-Regular.ttf", family: "Carlito",
              type: "Regular", family_aliases: ["DejaVu Sans"]),
        ] },
    ]
  end

  def metric_candidate_cases
    ["Calibri", "arial", "Times New Roman", "No Such Font"]
  end

  def font_dir_cases
    base = { root: "/fontist-env-root", home: "/home/u",
             fontconfig_file: "/nonexistent/fonts.conf",
             xdg_config_home: "/nonexistent/config" }
    [
      { name: "unix platform dirs", env: base.merge(os: "unix") },
      { name: "unix xdg data home and dirs",
        env: base.merge(os: "unix", xdg_data_home: "/data/u",
                        xdg_data_dirs: "/opt/share:/usr/local/share") },
      { name: "macos platform dirs", env: base.merge(os: "macos") },
      { name: "windows platform dirs",
        env: base.merge(os: "windows", windir: "C:/Windows",
                        local_app_data: "C:/Users/u/AppData/Local") },
      { name: "haiku platform dirs", env: base.merge(os: "haiku") },
      { name: "no platform dirs", env: base.merge(os: "none") },
    ]
  end

  # ---- golden normalizers (JSON-shaped views of typed tier results) ------ #

  def located_view(row)
    return nil if row.nil?

    JSON.parse(JSON.generate(row))
  end

  def resolution_view(resolution)
    {
      "face" => located_view(resolution.face),
      "requested_family" => resolution.requested_family,
      "requested_style" => resolution.requested_style,
      "original_missing" => resolution.original_missing,
      "substituted" => resolution.substituted,
      "fallback" => resolution.fallback,
      "exact_family" => resolution.exact_family,
      "exact_style" => resolution.exact_style,
    }
  end

  def substitute_view(substitute)
    {
      "family" => substitute.family,
      "original" => substitute.original,
      "original_missing" => substitute.original_missing,
    }
  end

  def family_info_view(info)
    {
      "family" => info.family,
      "group" => info.group,
      "native" => info.native,
    }
  end

  def axis_view(axis)
    {
      "tag" => axis.tag,
      "name" => axis.name,
      "min" => axis.min,
      "default" => axis.default,
      "max" => axis.max,
    }
  end

  # Paths are compared with forward slashes so a golden generated on one
  # host matches the same env described on another.
  def font_dirs_view(result)
    normalize = ->(paths) { Array(paths).map { |p| p.to_s.tr("\\", "/") } }
    {
      "font_dirs" => normalize.call(result["font_dirs"]),
      "office_dirs" => normalize.call(result["office_dirs"]),
    }
  end
end
