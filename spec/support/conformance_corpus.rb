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
          format: "ttf", variable_axes: [])
    {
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
end
