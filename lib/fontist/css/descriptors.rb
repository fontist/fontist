module Fontist
  module Css
    # @font-face descriptors for one face. Variable fonts describe their
    # wght, wdth and slnt axes as ranges; static fonts fall back to the
    # weight and italic flag the formula declares for the style.
    class Descriptors
      WEIGHT_AXIS = "wght".freeze
      WIDTH_AXIS = "wdth".freeze
      SLANT_AXIS = "slnt".freeze

      def initialize(metadata, face)
        @metadata = metadata
        @face = face
      end

      def weight
        axis = @metadata.axis(WEIGHT_AXIS)
        return @face.weight.to_s unless axis

        range(axis.min_value, axis.max_value) { |value| number(value) }
      end

      def stretch
        axis = @metadata.axis(WIDTH_AXIS)
        return unless axis

        range(axis.min_value, axis.max_value) { |value| "#{number(value)}%" }
      end

      def style
        axis = @metadata.axis(SLANT_AXIS)
        return @face.italic ? "italic" : "normal" unless axis

        oblique(axis)
      end

      private

      def oblique(axis)
        return "normal" if axis.min_value.zero? && axis.max_value.zero?
        if axis.min_value == axis.max_value
          return "oblique #{number(axis.min_value)}deg"
        end

        "oblique #{number(axis.min_value)}deg #{number(axis.max_value)}deg"
      end

      def range(first, last)
        first_value = yield(first)
        return first_value if first == last

        "#{first_value} #{yield(last)}"
      end

      def number(value)
        format("%g", value)
      end
    end
  end
end
