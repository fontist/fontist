require "lutaml/model"

module Fontist
  # Font relationships declared on a formula font (fontist/fontist#119):
  #
  # - substitutes_for: families this font can stand in for (for example
  #   D050000L substitutes_for ITC Zapf Dingbats)
  # - compatible_with: metric-compatible families
  # - style_of: the family this font is a stylistic alternative of
  #
  # fontconfig aliases and `fontist relationships` read this metadata;
  # fonts are never substituted silently by Fontist itself.
  class FontRelationships < Lutaml::Model::Serializable
    attribute :substitutes_for, :string, collection: true
    attribute :compatible_with, :string, collection: true
    attribute :style_of, :string

    key_value do
      map "substitutes_for", to: :substitutes_for
      map "compatible_with", to: :compatible_with
      map "style_of", to: :style_of
    end

    def empty?
      Array(substitutes_for).empty? && Array(compatible_with).empty? &&
        style_of.to_s.empty?
    end

    # Families this font can substitute for (style_of included).
    def target_families
      list = Array(substitutes_for) + Array(compatible_with)
      list << style_of if style_of
      list.map(&:to_s).reject { |name| name.strip.empty? }.uniq
    end

    def merge(other)
      return self if other.nil?

      self.class.new(
        substitutes_for: (Array(substitutes_for) + Array(other.substitutes_for)).uniq,
        compatible_with: (Array(compatible_with) + Array(other.compatible_with)).uniq,
        style_of: style_of || other.style_of,
      )
    end
  end
end
