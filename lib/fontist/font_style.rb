require "lutaml/model"

module Fontist
  # FontStyle - v5 font style with format metadata for multi-format support
  class FontStyle < Lutaml::Model::Serializable
    attribute :family_name, :string
    attribute :type, :string
    attribute :full_name, :string
    attribute :post_script_name, :string
    attribute :version, :string
    attribute :description, :string
    attribute :copyright, :string
    attribute :font, :string
    attribute :source_font, :string
    attribute :preferred_family_name, :string
    attribute :preferred_type, :string
    attribute :default_family_name, :string
    attribute :default_type, :string
    attribute :override, :string

    # v5 format metadata
    attribute :formats, :string, collection: true # ["ttf", "woff2"]
    attribute :variable_font, :boolean # true/false
    attribute :variable_axes, :string, collection: true # ["wght", "wdth"]
    attribute :source_resource, :string

    # Numeric weight declaration (fontist/fontist#575 Layer 2). Optional:
    # present only on exception styles — file-metadata disagreements,
    # nonstandard names, Regular-less families. When absent, the weight
    # derives at lookup from OS/2.usWeightClass and the canonical CSS name
    # mapping (Fontist::Weights).
    attribute :weight, :integer

    # OS/2 fsType embedding restrictions recorded from the font file, e.g.
    # ["restricted-license"], ["no-subsetting"]. Empty/absent means
    # installable embedding (fontist/fontist#218).
    attribute :embedding, :string, collection: true

    # Formula v6 per-style metadata (fontist/formulas#364): Unicode coverage,
    # GSUB/GPOS feature tags, color-font capabilities, fvar axes and named
    # instances, and the raw OS/2 fsType bitfield. All optional; v4/v5
    # formulas keep parsing unchanged.
    attribute :unicode, UnicodeCoverage
    attribute :opentype_features, :string, collection: true
    attribute :color_formats, :string, collection: true
    attribute :axes, VariationAxis, collection: true
    attribute :named_instances, NamedInstance, collection: true
    attribute :fs_type, :integer

    key_value do
      map "family_name", to: :family_name
      map "type", to: :type
      map "preferred_family_name", to: :preferred_family_name
      map "preferred_type", to: :preferred_type
      map "full_name", to: :full_name
      map "post_script_name", to: :post_script_name
      map "version", to: :version
      map "description", to: :description
      map "copyright", to: :copyright
      map "font", to: :font
      map "source_font", to: :source_font
      map "default_family_name", to: :default_family_name
      map "default_type", to: :default_type
      map "override", to: :override
      map "formats", to: :formats
      map "variable_font", to: :variable_font
      map "variable_axes", to: :variable_axes
      map "source_resource", to: :source_resource
      map "weight", to: :weight
      map "embedding", to: :embedding
      map "unicode", to: :unicode
      map "opentype_features", to: :opentype_features
      map "color_formats", to: :color_formats
      map "axes", to: :axes
      map "named_instances", to: :named_instances
      map "fs_type", to: :fs_type
    end

    # Helper to check if this is a variable font
    # Returns false if not set, true only if explicitly set to true
    def variable_font?
      variable_font == true
    end

    # Whether the style declares any formula v6 metadata field: the rule the
    # public catalog uses to include a style.
    def v6_metadata?
      !unicode.nil? ||
        !fs_type.nil? ||
        Array(opentype_features).any? ||
        Array(color_formats).any? ||
        Array(axes).any? ||
        Array(named_instances).any? ||
        Array(embedding).any?
    end
  end
end
