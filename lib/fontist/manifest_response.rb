require "lutaml/model"

module Fontist
  class ManifestResponseFontStyle < Lutaml::Model::Serializable
    attribute :type, :string
    attribute :full_name, :string
    attribute :weight, :integer
    attribute :paths, :string, collection: true

    # v5/font-file metadata carried by the matching formula style: whether
    # the face is a variable font and its axis tags (fontist/formulas#182).
    attribute :variable_font, :boolean
    attribute :variable_axes, :string, collection: true

    # Formula v6 metadata carried by the matching formula style
    # (fontist/formulas#364); absent when the formula declares none.
    attribute :unicode, UnicodeCoverage
    attribute :opentype_features, :string, collection: true, default: []
    attribute :color_formats, :string, collection: true, default: []
    attribute :axes, VariationAxis, collection: true, default: []
    attribute :named_instances, NamedInstance, collection: true, default: []
    attribute :fs_type, :integer
    attribute :embedding, :string, collection: true, default: []

    key_value do
      map "type", to: :type
      map "full_name", to: :full_name
      map "weight", to: :weight, render_nil: false
      map "paths", to: :paths
      map "variable_font", to: :variable_font, render_nil: false
      map "variable_axes", to: :variable_axes,
                           render_default: false, render_empty: false
      map "unicode", to: :unicode, render_nil: false
      map "opentype_features", to: :opentype_features,
                               render_default: false, render_empty: false
      map "color_formats", to: :color_formats,
                           render_default: false, render_empty: false
      map "axes", to: :axes, render_default: false, render_empty: false
      map "named_instances", to: :named_instances,
                             render_default: false, render_empty: false
      map "fs_type", to: :fs_type, render_nil: false
      map "embedding", to: :embedding,
                       render_default: false, render_empty: false
    end
  end

  class ManifestResponseFont < ManifestFont
    attribute :name, :string
    attribute :styles, ManifestResponseFontStyle, collection: true

    key_value do
      map "name", to: :name
      map "styles", to: :styles, child_mappings: {
        type: :key,
        full_name: :full_name,
        weight: :weight,
        paths: :paths,
        variable_font: :variable_font,
        variable_axes: :variable_axes,
        unicode: :unicode,
        opentype_features: :opentype_features,
        color_formats: :color_formats,
        axes: :axes,
        named_instances: :named_instances,
        fs_type: :fs_type,
        embedding: :embedding,
      }
    end

    def install(confirmation: "no", hide_licenses: false, no_progress: false,
location: nil)
      Fontist::Font.install(
        name,
        force: false,
        confirmation: confirmation,
        hide_licenses: hide_licenses,
        no_progress: no_progress,
        location: location,
      )
    end
  end

  # Yu Gothic:
  #   Bold:
  #     full_name: Yu Gothic Bold
  #     paths:
  #     - "/Applications/Microsoft Excel.app/Contents/Resources/DFonts/YuGothB.ttc"
  #     - "/Applications/Microsoft OneNote.app/Contents/Resources/DFonts/YuGothB.ttc"
  #   Regular:
  #     full_name: Yu Gothic Regular
  #     paths:
  #     - "/Applications/Microsoft Excel.app/Contents/Resources/DFonts/YuGothR.ttc"
  #     - "/Applications/Microsoft OneNote.app/Contents/Resources/DFonts/YuGothR.ttc"
  # Noto Sans Condensed:
  #   Regular:
  #     full_name: Noto Sans Condensed
  #     paths:
  #     - "/Users/foo/.fontist/fonts/NotoSans-Condensed.ttf"
  class ManifestResponse < Manifest
    instances :fonts, ManifestResponseFont

    def self.font_class
      ManifestResponseFont
    end
  end
end
