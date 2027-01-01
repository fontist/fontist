require_relative "format_spec"
require_relative "format_matcher"

module Fontist
  # Find fonts by their capabilities (axes, formats, etc.)
  #
  # Supports:
  # - Find fonts with specific variable axes
  # - Find fonts with any variable support
  # - Find fonts by category (sans-serif, monospace, etc.)
  #
  # Examples:
  #   FontFinder.by_axes(["wght", "wdth"])  # Fonts with both axes
  #   FontFinder.variable_fonts             # All variable fonts
  #   FontFinder.by_category("monospace")   # Monospace fonts
  #
  class FontFinder
    def initialize(format_spec: nil, category: nil, catalog: nil, family: nil)
      @format_spec = format_spec
      @category = category
      @catalog = catalog
      @family = family
    end

    # Find fonts that support ALL specified axes
    def by_axes(axes)
      raise ArgumentError, "axes must be an array" unless axes.is_a?(Array)

      matching_formulas.flat_map do |formula|
        next [] unless formula.v5?

        resources = each_resource(formula)
        resources = apply_format_filter(resources)
        resources.select do |resource|
          resource.variable_font? && axes_supported?(resource, axes)
        end.map do |resource|
          build_font_match(formula, resource.name, resource)
        end
      end.flatten
    end

    # Find all variable fonts
    def variable_fonts
      matching_formulas.flat_map do |formula|
        next [] unless formula.v5?

        resources = each_resource(formula)
        resources = apply_format_filter(resources)
        resources.select(&:variable_font?).map do |resource|
          build_font_match(formula, resource.name, resource)
        end
      end.flatten
    end

    # Find fonts offered in a format (ttf, otf, woff, woff2, ttc, otc)
    def by_format(format)
      matching_formulas.flat_map do |formula|
        next [] unless formula.v5?

        each_resource(formula).select do |resource|
          formula.resource_offers_format?(resource, format)
        end.map do |resource|
          build_font_match(formula, resource.name, resource, format: format)
        end
      end
    end

    # Find fonts by category
    def by_category(category)
      matching_formulas.select do |formula|
        extract_category(formula) == category
      end.map do |formula|
        resource_names = extract_resource_names(formula)
        FontMatch.new(
          name: formula.name,
          resources: resource_names,
          category: category,
          metadata: formula_metadata(formula),
        )
      end
    end

    # Find macOS supplementary (add-on) fonts, optionally filtered by
    # catalog version (--catalog, the macOS font framework number) and a
    # case-insensitive family substring (--family).
    def macos_addons
      matching_formulas.flat_map do |formula|
        next [] unless macos_addon_formula?(formula)

        catalog = macos_catalog(formula)
        next [] if @catalog && catalog != @catalog

        resources = macos_resources(formula)
        next [] if resources.empty?

        macos_family_names(formula).filter_map do |family|
          next unless matches_family?(formula, family)

          build_macos_match(formula, family, catalog, resources.first)
        end
      end.uniq { |match| [match.name.downcase, match.formula] }
    end

    private

    # Supplementary fonts live under Formulas/macos/ (macos_import? is only
    # recorded on newer imports; the older top-level formulas predate it).
    def macos_addon_formula?(formula)
      formula.macos_import? || formula.key.to_s.start_with?("macos/")
    end

    def macos_catalog(formula)
      source = formula.import_source
      source.framework_version if source.is_a?(MacosImportSource)
    end

    def macos_resources(formula)
      resources = each_resource(formula)
      return resources unless @format_spec&.format

      resources.select do |resource|
        formula.resource_offers_format?(resource, @format_spec.format)
      end
    end

    def macos_family_names(formula)
      names = formula.all_fonts.filter_map(&:name)
      names = [formula.name] if names.empty?
      names.uniq(&:downcase)
    end

    def matches_family?(formula, family)
      return true unless @family

      wanted = @family.to_s.downcase
      family.to_s.downcase.include?(wanted) ||
        formula.name.to_s.downcase.include?(wanted)
    end

    def build_macos_match(formula, family, catalog, resource)
      FontMatch.new(
        name: family,
        resource: resource&.name,
        format: resource&.format,
        formula: formula.key,
        catalog: catalog,
        metadata: formula_metadata(formula),
      )
    end

    def each_resource(formula)
      return [] unless formula.resources

      Array(formula.resources)
    end

    def extract_resource_names(formula)
      return [] unless formula.resources

      Array(formula.resources).filter_map(&:name)
    end

    def build_font_match(formula, name, resource, format: resource.format)
      FontMatch.new(
        name: formula.name,
        resource: name,
        axes: resource.axes_tags,
        format: format,
        category: extract_category(formula),
        metadata: formula_metadata(formula),
      )
    end

    # The formula's public v6 metadata projection, or nil when the formula
    # carries none (fontist/formulas#364).
    def formula_metadata(formula)
      metadata = formula.metadata
      metadata if metadata.has_metadata
    rescue StandardError
      nil
    end

    def matching_formulas
      @matching_formulas ||= Formula.all.select do |formula|
        next false if @category && extract_category(formula) != @category

        true
      end
    end

    def axes_supported?(resource, required_axes)
      available = resource.axes_tags
      required_axes.all? { |axis| available.include?(axis.to_s) }
    end

    def extract_category(formula)
      # Extract from formula metadata if available
      # Note: Formula does not have a category attribute currently
      # Category is detected from name heuristics
      detect_category_from_name(formula.name)
    end

    def detect_category_from_name(name)
      # Heuristics for common patterns
      return "monospace" if name.match?(/mono/i)
      return "sans-serif" if name.match?(/sans[-\s]?serif/i)
      return "serif" if name.match?(/serif/i)

      "sans-serif"
    end

    def apply_format_filter(resources)
      return resources unless @format_spec&.has_constraints?

      matcher = FormatMatcher.new(@format_spec)
      matcher.filter_resources(resources)
    end
  end

  # Result object for font matches
  class FontMatch
    attr_reader :name, :resource, :axes, :format, :category, :resources,
                :formula, :catalog, :metadata

    def initialize(name:, resource: nil, axes: [], format: nil,
                   category: nil, resources: nil, formula: nil, catalog: nil,
                   metadata: nil)
      @name = name
      @resource = resource
      @axes = axes
      @format = format
      @category = category
      @resources = resources
      @formula = formula
      @catalog = catalog
      @metadata = metadata
    end

    def to_h
      {
        name: name,
        resource: resource,
        resources: resources,
        axes: axes,
        format: format,
        category: category,
        formula: formula,
        catalog: catalog,
        metadata: metadata&.to_hash,
      }.compact
    end
  end
end
