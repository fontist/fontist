module Fontist
  # Prompts the user to choose among several formulas providing a font
  # (`fontist install --choose-formula`).
  class FormulaChoice
    def initialize(font_name, formulas)
      @font_name = font_name
      @formulas = formulas
    end

    # Returns the chosen formula, or nil when no valid choice was made.
    def call
      return @formulas.first if @formulas.size <= 1

      print_options
      answer = Fontist.ui.ask(
        "Type a number to choose a formula (press ENTER for the default):",
      ).to_s.strip
      return @formulas.first if answer.empty?

      index = Integer(answer, exception: false)
      return unless index && index.between?(1, @formulas.size)

      @formulas[index - 1]
    end

    private

    def print_options
      Fontist.ui.say("Several formulas provide '#{@font_name}':")
      @formulas.each_with_index do |formula, index|
        Fontist.ui.say("[#{index + 1}] #{formula.key} " \
                       "(#{formula.license_label}; #{versions(formula)})")
      end
    end

    def versions(formula)
      list = formula.fonts_by_name(@font_name).flat_map(&:styles)
        .filter_map(&:version).uniq
      list.empty? ? "version unknown" : list.join(", ")
    end
  end
end
