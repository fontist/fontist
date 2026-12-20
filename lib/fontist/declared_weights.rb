# frozen_string_literal: true

module Fontist
  # The declared weights of one formula: one {DeclaredWeight} per style that
  # declares a `weight:`. A declaration belongs to the style that made it —
  # its family name and style type, both lowercased (fontist/formulas#327).
  #
  # Built by Fontist::Native.declared_weights_from_yaml on the Rust tier and
  # directly from the formula's styles on the Ruby tier; both return this
  # same type.
  class DeclaredWeights
    include Enumerable

    # One declared weight: the style's family, its type and its weight.
    DeclaredWeight = Struct.new(:family_name, :style_type, :weight,
                                keyword_init: true)

    attr_reader :entries

    # @param rows [Array<Array>] `[family_name, style_type, weight]` triples
    def initialize(rows = [])
      @entries = rows.map do |family_name, style_type, weight|
        DeclaredWeight.new(
          family_name: family_name.to_s.downcase,
          style_type: style_type&.to_s&.downcase,
          weight: weight,
        )
      end
      @by_key = @entries.to_h do |entry|
        [[entry.family_name, entry.style_type], entry.weight]
      end
    end

    # The declared weight for the family and style type, or nil.
    #
    # @param family_name [String, Symbol]
    # @param style_type [String, Symbol, nil]
    # @return [Integer, nil]
    def for(family_name, style_type)
      @by_key[[family_name.to_s.downcase, style_type&.to_s&.downcase]]
    end

    def each(&block)
      @entries.each(&block)
    end

    def size
      @entries.size
    end

    def empty?
      @entries.empty?
    end
  end
end
