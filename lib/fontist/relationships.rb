module Fontist
  # Font relationship lookups (fontist/fontist#119, #336).
  #
  # Relationships are declared on formula fonts (see FontRelationships):
  # a font that `substitutes_for` a family is a drop-in replacement the
  # user can choose explicitly; Fontist never swaps fonts silently.
  module Relationships
    RelationshipMatch = Struct.new(:family, :formula, :license_label,
                                   :relationships, keyword_init: true) do
      def targets
        relationships.target_families
      end
    end

    class << self
      # Relationships declared for +family+ across the formulas naming it.
      def declared(family, context: nil)
        Fontist.with_context(context) do
          Formula.find_many(family.to_s).reduce(FontRelationships.new) do |acc, formula|
            formula.all_fonts.each do |font|
              next unless family_font?(font, family)

              rel = font.relationships
              acc = acc.merge(rel) if rel
            end
            acc
          end
        end
      end

      # Fonts whose declared relationships allow them to stand in for
      # +family+, as RelationshipMatch values.
      def substitutes(family, context: nil)
        Fontist.with_context(context) do
          wanted = family.to_s
          entries(context).select do |entry|
            entry.targets.any? { |target| target.casecmp?(wanted) }
          end
        end
      end

      private

      def family_font?(font, family)
        return true if font.name.to_s.casecmp?(family.to_s)

        Array(font.styles).any? do |style|
          style.family_name.to_s.casecmp?(family.to_s) ||
            style.preferred_family_name.to_s.casecmp?(family.to_s)
        end
      end

      def entries(context)
        Fontist.with_context(context) do
          Fontist.context.local_fetch(:font_relationship_entries) do
            Formula.all.flat_map do |formula|
              formula.font_relationships.map do |entry|
                RelationshipMatch.new(
                  family: entry[:family],
                  formula: formula.key,
                  license_label: formula.license_label,
                  relationships: entry[:relationships],
                )
              end
            end
          end
        end
      end
    end
  end
end
