module Fontist
  module Mcp
    class SearchFonts < Tool
      tool_name "search_fonts"
      tool_description(
        "Search and discover Fontist formulas by family name, format, " \
        "variable axes and license. Returns deterministic, sorted metadata " \
        "for each matching formula without installing or downloading anything.",
      )
      hints(
        "readOnlyHint" => true,
        "idempotentHint" => true,
        "openWorldHint" => false,
      )
      schema(
        "type" => "object",
        "properties" => {
          "query" => {
            "type" => "string",
            "minLength" => 0,
            "description" => "Case-insensitive substring matched against " \
                             "formula family names; omit to list all formulas",
          },
          "format" => {
            "type" => "string",
            "description" => "Only formulas offering this format " \
                             "(ttf, otf, woff, woff2, ttc, otc)",
          },
          "variable" => {
            "type" => "boolean",
            "description" => "true: only variable-capable formulas; " \
                             "false: only static-only formulas",
          },
          "axes" => {
            "type" => "array",
            "items" => { "type" => "string" },
            "description" => "Variable axis tags the formula must support " \
                             "(e.g. [\"wght\", \"wdth\"])",
          },
          "license" => {
            "type" => "string",
            "description" => "License selector: open, proprietary, or an " \
                             "SPDX identifier (e.g. OFL-1.1)",
          },
          "limit" => {
            "type" => "integer",
            "minimum" => 1,
            "maximum" => 500,
            "default" => 50,
            "description" => "Maximum number of formulas to return",
          },
        },
        "additionalProperties" => false,
      )

      # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
      def perform(arguments)
        query = normalize(arguments.fetch("query", ""))
        limit = arguments.fetch("limit", 50)
        paths = matching_paths(query)
        selected, total = select_formulas(paths, arguments, limit)
        summaries = sort_formulas(selected).first(limit)
          .map { |formula| summary(formula) }
        {
          "total" => total,
          "count" => summaries.size,
          "fonts" => summaries,
        }
      end

      private

      def normalize(text)
        text.to_s.strip.downcase
      end

      def filters?(arguments)
        %w[format variable axes license].any? { |key| arguments.key?(key) }
      end

      def select_formulas(paths, arguments, limit)
        if filters?(arguments)
          selected = load_formulas(paths).select do |formula|
            matches?(formula, arguments)
          end
          [selected, selected.size]
        else
          [load_formulas(paths.first(limit)), paths.size]
        end
      end

      def sort_formulas(formulas)
        formulas.sort_by do |formula|
          [formula.key.to_s.downcase, formula.name.to_s.downcase]
        end
      end

      # rubocop:disable-next Metrics/AbcSize
      def matching_paths(query)
        lookup = Indexes::FontIndex.lookup_index
        keys = if query.empty?
                 lookup.keys
               else
                 lookup.keys.select { |key| key.to_s.downcase.include?(query) }
               end
        keys.flat_map { |key| lookup.paths_for_key(key) }.uniq.sort
      end

      def load_formulas(paths)
        paths.filter_map { |path| Formula.from_file(formula_path(path)) }
          .uniq(&:key)
      end

      def formula_path(path)
        Fontist.formulas_path.join(path.to_s).to_s
      end

      def matches?(formula, arguments)
        return false unless matches_license?(formula, arguments)
        return false unless matches_variable?(formula, arguments)
        return false unless matches_axes?(formula, arguments)

        matches_format?(formula, arguments)
      end

      def matches_license?(formula, arguments)
        selector = arguments["license"]
        selector.nil? || formula.matches_license?(selector)
      end

      def matches_variable?(formula, arguments)
        return true unless arguments.key?("variable")

        variable?(formula) == arguments["variable"]
      end

      def matches_axes?(formula, arguments)
        wanted = arguments["axes"]
        return true if wanted.nil? || wanted.empty?

        available = axes(formula)
        wanted.map { |tag| tag.to_s.downcase }.all? do |tag|
          available.include?(tag)
        end
      end

      def matches_format?(formula, arguments)
        format = arguments["format"]
        return true if format.nil? || format.empty?

        formats(formula).include?(format.to_s.downcase)
      end

      # rubocop:disable-next Metrics/MethodLength
      def summary(formula)
        {
          "key" => formula.key.to_s,
          "name" => formula.name.to_s,
          "fonts" => font_names(formula),
          "formats" => formats(formula),
          "axes" => axes(formula),
          "variable" => variable?(formula),
          "license" => formula.license_label,
          "license_type" => formula.license_type.to_s,
          "restricted" => formula.restricted?,
        }
      end

      def font_names(formula)
        formula.all_fonts.filter_map(&:name).map(&:to_s).uniq.sort
      end

      def styles(formula)
        formula.all_fonts.flat_map(&:styles)
      end

      def axes(formula)
        resource_axes = Array(formula.resources).flat_map(&:axes_tags)
        style_axes = styles(formula).flat_map do |style|
          Array(style.variable_axes)
        end
        (resource_axes + style_axes).map { |tag| tag.to_s.downcase }
          .uniq.sort
      end

      # rubocop:disable-next Metrics/AbcSize, Metrics/CyclomaticComplexity
      def formats(formula)
        resource_formats = Array(formula.resources).filter_map do |resource|
          resource.format&.to_s&.downcase
        end
        style_formats = styles(formula).flat_map do |style|
          Array(style.formats)
        end.map { |format| format.to_s.downcase }
        (resource_formats + style_formats).reject(&:empty?).uniq.sort
      end

      def variable?(formula)
        Array(formula.resources).any?(&:variable_font?) ||
          styles(formula).any?(&:variable_font?)
      end
    end
  end
end
