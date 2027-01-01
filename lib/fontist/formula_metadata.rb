require "lutaml/model"

module Fontist
  # Per-style Unicode coverage from the font's cmap
  # (`schema/formula-v6.schema.json`, fontist/formulas#364).
  class UnicodeCoverage < Lutaml::Model::Serializable
    attribute :total_codepoints, :integer
    attribute :ranges, :string, collection: true, default: []
    attribute :blocks, :string, collection: true, default: []
    attribute :scripts, :string, collection: true, default: []

    key_value do
      map "total_codepoints", to: :total_codepoints
      map "ranges", to: :ranges
      map "blocks", to: :blocks, render_default: false, render_empty: false
      map "scripts", to: :scripts, render_default: false, render_empty: false
    end
  end

  # One variable-font axis from fvar: min <= default <= max.
  class VariationAxis < Lutaml::Model::Serializable
    attribute :tag, :string
    attribute :name, :string
    attribute :min, :float
    attribute :default, :float
    attribute :max, :float

    key_value do
      map "tag", to: :tag
      map "name", to: :name, render_nil: false
      map "min", to: :min
      map "default", to: :default
      map "max", to: :max
    end
  end

  # One named instance from fvar: axis coordinates keyed by axis tag.
  class NamedInstance < Lutaml::Model::Serializable
    attribute :name, :string
    attribute :postscript_name, :string
    attribute :coordinates, :hash

    key_value do
      map "name", to: :name
      map "postscript_name", to: :postscript_name, render_nil: false
      map "coordinates", to: :coordinates
    end
  end

  # One metadata-bearing style entry of the formula catalog projection
  # (same shape as the public formula-metadata.json styles): identity fields
  # plus the v6 metadata fields at the same level, snake_case, with empty
  # arrays and false flags omitted on serialization.
  class FormulaMetadataStyle < Lutaml::Model::Serializable
    attribute :family_name, :string
    attribute :type, :string
    attribute :font, :string
    attribute :formats, :string, collection: true, default: []
    attribute :variable_font, :boolean, default: false
    attribute :variable_axes, :string, collection: true, default: []
    attribute :weight, :integer
    attribute :unicode, UnicodeCoverage
    attribute :opentype_features, :string, collection: true, default: []
    attribute :color_formats, :string, collection: true, default: []
    attribute :axes, VariationAxis, collection: true, default: []
    attribute :named_instances, NamedInstance, collection: true, default: []
    attribute :fs_type, :integer
    attribute :embedding, :string, collection: true, default: []

    key_value do
      map "family_name", to: :family_name
      map "type", to: :type
      map "font", to: :font, render_nil: false
      map "formats", to: :formats, render_default: false, render_empty: false
      map "variable_font", to: :variable_font, render_default: false
      map "variable_axes", to: :variable_axes, render_default: false,
                           render_empty: false
      map "weight", to: :weight, render_nil: false
      map "unicode", to: :unicode, render_nil: false
      map "opentype_features", to: :opentype_features, render_default: false,
                               render_empty: false
      map "color_formats", to: :color_formats, render_default: false,
                           render_empty: false
      map "axes", to: :axes, render_default: false, render_empty: false
      map "named_instances", to: :named_instances, render_default: false,
                             render_empty: false
      map "fs_type", to: :fs_type, render_nil: false
      map "embedding", to: :embedding, render_default: false,
                       render_empty: false
    end
  end

  # The public formula metadata projection (`Fontist::Formula#metadata`):
  # declared schema version, v5-compatibility flag, whether any style
  # carries metadata, and the metadata-bearing styles in all_fonts order.
  class FormulaMetadata < Lutaml::Model::Serializable
    attribute :schema_version, :integer
    attribute :v5_compatible, :boolean, default: false
    attribute :has_metadata, :boolean, default: false
    attribute :styles, FormulaMetadataStyle, collection: true, default: []

    key_value do
      map "schema_version", to: :schema_version, render_nil: false
      map "v5_compatible", to: :v5_compatible
      map "has_metadata", to: :has_metadata
      map "styles", to: :styles, render_empty: true
    end
  end
end
