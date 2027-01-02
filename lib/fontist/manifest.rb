require "lutaml/model"
require_relative "format_matcher"
require_relative "format_spec"

module Fontist
  class ManifestFont < Lutaml::Model::Serializable
    attribute :name, :string
    attribute :styles, :string, collection: true

    # Format specification (if not available, will transcode using Fontisan)
    attribute :format, :string
    attribute :variable_axes, :string, collection: true
    attribute :prefer_variable, :boolean, default: false
    attribute :variable, :boolean
    attribute :all_variants, :boolean, default: false

    # Transcoding options
    attribute :transcode_path, :string
    attribute :keep_original, :boolean, default: true

    # Collection options
    attribute :collection_index, :integer

    # Font operations (subsetting, conversion failure handling)
    attribute :subset_unicodes, :string
    attribute :subset_text, :string
    attribute :fallback_to_original, :boolean, default: false
    attribute :instance, :string

    # Numeric weights the family must offer as static cuts (see FormatSpec)
    attribute :weights, :integer, collection: true

    # Build FormatSpec from attributes
    def format_spec
      FormatSpec.new(
        format: format,
        variable_axes: variable_axes,
        prefer_variable: prefer_variable,
        variable: variable,
        all_variants: all_variants,
        transcode_path: transcode_path,
        keep_original: keep_original,
        collection_index: collection_index,
        subset_unicodes: subset_unicodes,
        subset_text: subset_text,
        fallback_to_original: fallback_to_original,
        instance: instance,
        weights: weights,
      )
    end

    def style_paths(locations: false)
      ary = Array(styles)
      (ary.empty? ? [nil] : ary).flat_map do |style|
        find_font_with_name(name, style).tap do |x|
          raise Errors::MissingFontError.new(name, style) if x.nil? && locations
        end
      end.compact
    end

    # One file per style and weight for a renderer to use: the indexes are
    # searched fontist, then user, then system, so the first entry of a cut
    # is the fontist-managed file when one exists. A cut's label is its
    # typographic subfamily where the RIBBI scheme folded the weight into
    # the family name ("Source Sans 3 SemiBold" / "Regular" is SemiBold).
    # A variable file stands in only when the label has no static: the
    # variable's own weight is one point on a range and need not equal the
    # static cut's, so the static/variable decision is made per label
    # before cuts are grouped (fontist/fontist#601). A variable: request
    # prefers the variable file; all_variants keeps every file
    # (fontist/fontist#591). The selection and grouping run in the selected
    # product-kernel tier (Fontist::Engine).
    def group_paths(locations: false)
      entries = style_paths(locations: locations)
      rows = entries.map { |entry| Fontist::KernelSurface.located_row(entry) }
      Fontist::Engine.manifest_group_paths(rows).each_with_object({}) do |cut, groups|
        groups[[cut.type, cut.weight]] = {
          "full_name" => cut.full_name,
          "weight" => cut.weight,
          "paths" => cut.paths,
        }
      end
    end

    def find_font_with_name(font, style)
      located = Array(Fontist::SystemFont.find_styles(font, style)) +
        Fontist::SystemFont.typographic_family_cuts(font, style) +
        Fontist::SystemFont.sibling_family_cuts(font, style)
      located = located.uniq { |entry| [entry.path, entry.collection_index] }
      return if located.empty?

      rows = located.map { |entry| Fontist::KernelSurface.located_row(entry) }
      rows = prefer_formula_faces(font, style, rows)
      by_key = located.to_h do |entry|
        [[entry.path, entry.collection_index], entry]
      end
      Fontist::Engine.manifest_select_located(rows, format_spec).filter_map do |row|
        by_key[[row[:path], row[:collection_index]]]
      end
    end

    # True when every located file fails the font's static/variant spec —
    # e.g. only a variable font's named instance resolves a variable: false
    # request — so installation must fetch files that actually match.
    # With the static default, variable files on disk also do not satisfy a
    # plain request when the formula offers static files: stale variable
    # installs from older fontist versions would otherwise shadow the
    # statics forever.
    def unsatisfied_by_spec?
      located = style_paths
      return true if located.empty?

      return true if static_default_shadowed_by_variable?(located)

      return false unless format_spec.has_constraints?

      matcher = FormatMatcher.new(format_spec)
      located.all? { |indexed| !matcher.matches_indexed_font?(indexed) }
    end

    def static_default_shadowed_by_variable?(located)
      return false if format_spec.variable_requested?
      return false if format_spec.all_variants

      located.all? { |indexed| indexed.variable_font } &&
        located.any? { |indexed| indexed.variable_font } &&
        Fontist::Formula.offers_static_variant?(name)
    end

    def install(confirmation: "no", hide_licenses: false, no_progress: false,
               location: nil)
      validate_location_parameter!(location)
      validate_platform_compatibility!

      Fontist::Font.install(
        name,
        force: true,
        confirmation: confirmation,
        hide_licenses: hide_licenses,
        no_progress: no_progress,
        location: location,
        format_spec: format_spec,
      )
    rescue Fontist::Errors::PlatformMismatchError => e
      # Re-raise with clear context for manifest users
      Fontist.ui.error(e.message)
      raise
    end

    def to_response(locations: false)
      groups = group_paths(locations: locations)

      return self if groups.empty?

      metadata_styles = formula_metadata_styles
      ManifestResponseFont.new(
        name: name,
        styles: groups.map do |(label, weight), details|
          response_style = ManifestResponseFontStyle.new(
            type: label,
            full_name: details["full_name"],
            weight: weight,
            paths: details["paths"],
          )
          attach_formula_metadata(response_style, metadata_styles, label,
                                  weight)
          response_style
        end,
      )
    end

    # The styles of the formulas serving this font, used to enrich the
    # manifest response with the v5 variable flag (fontist/formulas#182) and
    # the formula v6 metadata (fontist/formulas#364).
    def formula_metadata_styles
      Fontist::Formula.find_many(name).flat_map do |formula|
        formula.all_fonts.flat_map(&:styles)
      end
    rescue StandardError
      []
    end

    def attach_formula_metadata(style, candidates, label, weight)
      return if candidates.empty?

      matching = candidates.select do |candidate|
        metadata_style_matches?(candidate, label)
      end
      candidate = matching.find do |item|
        weight.nil? || item.weight.nil? || item.weight == weight
      end || matching.first
      return unless candidate

      style.variable_font = candidate.variable_font?
      style.variable_axes = candidate.variable_axes
      return unless candidate.v6_metadata?

      style.unicode = candidate.unicode
      style.opentype_features = candidate.opentype_features
      style.color_formats = candidate.color_formats
      style.axes = candidate.axes
      style.named_instances = candidate.named_instances
      style.fs_type = candidate.fs_type
      style.embedding = candidate.embedding
    end

    def metadata_style_matches?(style, label)
      family_match = style.family_name.to_s.casecmp?(name.to_s) ||
        style.preferred_family_name.to_s.casecmp?(name.to_s)
      return false unless family_match

      style.type.to_s.casecmp?(label.to_s) ||
        style.preferred_type.to_s.casecmp?(label.to_s)
    end

    def group_paths_empty?
      group_paths.compact.empty?
    end

    private

    # Deterministic tie-break when several installed faces compete for the
    # same [style label, weight] cut (fontist/fontist#714). The selected
    # formula's face (filename or PostScript name) is placed first in each
    # duplicate cut, and the skipped duplicates are reported once.
    def prefer_formula_faces(font, style, rows)
      return rows if rows.size < 2 || format_spec.all_variants

      duplicates = duplicate_face_cuts(rows)
      return rows if duplicates.empty?

      apply_formula_preferences(font, style, rows, duplicates)
    end

    def apply_formula_preferences(font, style, rows, duplicates)
      formulas = selected_formulas_for(font)
      reordered = rows.dup
      duplicates.each do |cut|
        prefer_formula_cut(font, style, formulas, reordered, cut)
      end
      reordered
    end

    def prefer_formula_cut(font, style, formulas, rows, cut)
      label, weight, candidates = cut
      preference = formula_face_preference(formulas, font, label, style,
                                           candidates)
      ordered = preferred_face_order(candidates, preference)
      assign_ordered_faces(rows, candidates, ordered) if ordered != candidates
      warn_duplicate_faces(font, label, weight, ordered.first, ordered.drop(1))
    end

    # The candidates that actually compete for a cut under the static-default
    # or variable-request selection contract (all_variants keeps every file).
    def duplicate_face_cuts(rows)
      by_label = rows.group_by { |row| formula_style_label(row) }
      by_label.flat_map do |label, entries|
        next [] if entries.size < 2

        duplicate_cuts_for_label(label, entries)
      end
    end

    def duplicate_cuts_for_label(label, entries)
      if format_spec.variable_requested?
        duplicate_variable_cuts(label, entries)
      else
        duplicate_static_cuts(label, entries)
      end
    end

    def duplicate_static_cuts(label, entries)
      static = entries.reject { |row| row[:variable_font] == true }
      candidates = static.empty? ? entries : static
      group_by_weight(candidates).filter_map do |weight, group|
        [label, weight, group] if group.size > 1
      end
    end

    def duplicate_variable_cuts(label, entries)
      group_by_weight(entries).filter_map do |weight, group|
        variable = group.select { |row| row[:variable_font] == true }
        candidates = variable.empty? ? group : variable
        [label, weight, candidates] if candidates.size > 1
      end
    end

    def group_by_weight(entries)
      entries.group_by { |row| cut_weight_for_row(row) }
    end

    # Mirrors the kernel tiers' style label: the typographic subfamily when
    # the RIBBI scheme folded the weight into the family name, else the type.
    def formula_style_label(row)
      preferred = row[:preferred_family_name]
      folded = !preferred.nil? &&
        !preferred.to_s.casecmp?(row[:family_name].to_s)
      return row[:preferred_subfamily_name] if
        folded && row[:preferred_subfamily_name]

      row[:type].to_s
    end

    # Mirrors the kernel tiers' cut weight: the face's OS/2 weight, else the
    # canonical CSS mapping of the style label.
    def cut_weight_for_row(row)
      Fontist::Engine.file_weight(
        row[:path], font_index: row[:collection_index]
      ) || Fontist::Engine.canonical_for(formula_style_label(row))
    end

    # The formula(s) existing selection logic picks for this font, honoring
    # the manifest entry's format spec. Any selection failure leaves the
    # original path order untouched.
    def selected_formulas_for(font)
      candidates = selectable_formulas(Array(Fontist::Formula.find_many(font)))
      return [] if candidates.empty?

      Fontist::FormulaPicker.new(font, format_spec: format_spec)
        .call(candidates)
    rescue StandardError => e
      formula_preference_debug(font, e)
      []
    end

    def selectable_formulas(formulas)
      supported = formulas.select do |formula|
        formula_supported_on_platform?(formula)
      end
      downloadable = supported.select(&:downloadable?)
      downloadable.empty? ? supported : downloadable
    end

    def formula_preference_debug(font, error)
      Fontist.ui.debug(
        "Formula face preference skipped for #{font}: #{error.message}",
      )
    end

    def formula_supported_on_platform?(formula)
      return true if formula.platforms.nil?

      formula.platforms.any? do |platform|
        Fontist::Utils::System.match?(platform)
      end
    end

    def formula_face_preference(formulas, font, label, style, candidates)
      families = accepted_formula_families(font, candidates)
      labels = [label, style].compact.map { |name| name.to_s.downcase }
      faces = collect_cut_faces(formulas, families, labels)
      { filenames: faces[:filenames].uniq,
        postscript_names: faces[:postscript_names].uniq }
    rescue StandardError => e
      formula_preference_debug(font, e)
      { filenames: [], postscript_names: [] }
    end

    def collect_cut_faces(formulas, families, labels)
      faces = { filenames: [], postscript_names: [] }
      match_formula_styles(formulas, families, labels).each do |style|
        collect_formula_face(style, faces)
      end
      faces
    end

    def match_formula_styles(formulas, families, labels)
      formulas.flat_map do |formula|
        formula.all_fonts.flat_map do |font_model|
          font_model.styles.select do |style|
            formula_style_matches_cut?(font_model, style, families, labels)
          end
        end
      end
    end

    def accepted_formula_families(font, candidates)
      names = [font] + candidates.flat_map do |row|
        [row[:family_name], row[:preferred_family_name]]
      end
      names.compact.map { |name| name.to_s.downcase }.uniq
    end

    def formula_style_matches_cut?(font_model, style, families, labels)
      return false unless formula_family_matches?(font_model, style, families)

      labels.empty? || formula_label_matches?(style, labels)
    end

    def formula_family_matches?(font_model, style, families)
      names = [
        font_model.name, style.family_name, style.preferred_family_name,
        style.default_family_name
      ]
      names.compact.any? { |name| families.include?(name.to_s.downcase) }
    end

    def formula_label_matches?(style, labels)
      names = [style.type, style.preferred_type, style.default_type]
      names.compact.any? { |name| labels.include?(name.to_s.downcase) }
    end

    def collect_formula_face(style, faces)
      [style.font, style.source_font].each do |filename|
        add_formula_filename(faces, filename)
      end
      add_formula_postscript(faces, style.post_script_name)
    end

    def add_formula_filename(faces, filename)
      return if filename.nil? || filename.to_s.empty?

      faces[:filenames] << File.basename(filename.to_s)
    end

    def add_formula_postscript(faces, postscript)
      postscript = postscript.to_s
      faces[:postscript_names] << postscript unless postscript.empty?
    end

    # Matches come first in their original order; ties and unknown faces
    # keep the original order.
    def preferred_face_order(candidates, preference)
      filenames = preference.fetch(:filenames)
      postscripts = preference.fetch(:postscript_names)
      return candidates if filenames.empty? && postscripts.empty?

      matching, others = candidates.partition do |row|
        formula_face_match?(row, filenames, postscripts)
      end
      matching + others
    end

    def formula_face_match?(row, filenames, postscripts)
      basename = File.basename(row[:path].to_s)
      return true if filenames.any? { |name| name.casecmp?(basename) }

      postscript = row[:postscript_name].to_s
      return false if postscript.empty?

      postscripts.any? { |name| name.casecmp?(postscript) }
    end

    def assign_ordered_faces(rows, candidates, ordered)
      positions = rows.each_index.select do |index|
        candidates.any? { |candidate| candidate.equal?(rows[index]) }
      end
      positions.each_with_index do |position, offset|
        rows[position] = ordered[offset]
      end
    end

    def warn_duplicate_faces(font, label, weight, selected, skipped)
      return if skipped.empty?

      weight_note = weight.nil? ? "" : " (weight #{weight})"
      skipped_paths = skipped.map { |row| face_path_description(row) }
      Fontist.ui.warn(
        "Duplicate font faces for '#{font}' #{label}#{weight_note}: " \
        "using #{face_path_description(selected)}; " \
        "skipping #{skipped_paths.join(', ')}",
      )
    end

    def face_path_description(row)
      index = row[:collection_index]
      index.nil? ? row[:path].to_s : "#{row[:path]}##{index}"
    end

    def validate_location_parameter!(location)
      return unless location
      return if location.is_a?(Symbol)

      raise ArgumentError,
            "location must be a Symbol (e.g., :fontist, :user, :system), got #{location.class}"
    end

    def validate_platform_compatibility!
      formula = Fontist::Formula.find_many(name)
      return if formula.empty?
      return if formula.any?(&:compatible_with_platform?)

      raise Fontist::Errors::PlatformMismatchError.new(
        name,
        formula.map(&:platforms).flatten.uniq,
        Fontist::Utils::System.user_os,
      )
    end
  end

  # Manifest class for managing font manifests.
  class Manifest < Lutaml::Model::Collection
    instances :fonts, ManifestFont

    # TODO: Re-enable these when
    key_value do
      map to: :fonts, root_mappings: {
        name: :key,
        styles: :value,
      }
    end

    # Font options a manifest entry can carry next to its styles:
    #
    #   Roboto:
    #     styles: [Regular, Bold]
    #     format: woff2
    #
    # The plain form `Roboto: [Regular, Bold]` stays valid.
    FONT_OPTIONS = RactorSupport.deep_freeze(
      %w[format variable_axes prefer_variable variable
         all_variants transcode_path
         keep_original collection_index subset_unicodes
         subset_text fallback_to_original instance weights],
    )

    def self.from_yaml(content, options = {})
      context = options.delete(:context)
      Fontist.with_context(context) do
        data = YAML.safe_load(content)
        next super unless data.is_a?(Hash) && data.values.any?(Hash)

        plain, font_options = split_font_options(data)
        super(plain.to_yaml, options).tap do |manifest|
          manifest.apply_font_options(font_options)
        end
      end
    end

    def self.split_font_options(data)
      font_options = {}
      plain = data.to_h do |name, value|
        next [name, value] unless value.is_a?(Hash)

        font_options[name] = font_options_of(name, value)
        [name, value["styles"] || value[:styles]]
      end
      [plain, font_options]
    end

    def self.font_options_of(name, value)
      value = value.transform_keys(&:to_s)
      unknown = value.keys - FONT_OPTIONS - ["styles"]
      unless unknown.empty?
        raise Fontist::Errors::ManifestCouldNotBeReadError,
              "Unknown option(s) for '#{name}': #{unknown.join(', ')}"
      end

      value.slice(*FONT_OPTIONS)
    end

    def apply_font_options(font_options)
      Array(fonts).each do |font|
        font_options.fetch(font.name, {}).each do |key, value|
          font.public_send(:"#{key}=", value)
        end
      end
    end

    def self.from_file(path, locations: false, context: nil)
      Fontist.with_context(context) do
        Fontist.ui.debug("Manifest: #{path}")

        manifest_model = model_from_file(path)

        # Use performance optimizations for faster manifest compilation
        with_performance_optimizations do
          manifest_model.to_response(locations: locations)
        end
      end
    end

    # The parsed manifest model with per-font options intact — from_file
    # collapses resolved fonts into a response whose entries have lost
    # them, so install flows that honor variable:/all_variants: must
    # start here instead.
    def self.model_from_file(path, context: nil)
      Fontist.with_context(context) do
        validate_manifest_path!(path)

        begin
          from_yaml(File.read(path).strip)
        rescue StandardError => e
          raise Fontist::Errors::ManifestCouldNotBeReadError,
                "Manifest file could not be read: #{e.message}"
        end
      end
    end

    def self.validate_manifest_path!(path)
      unless File.exist?(path)
        raise Fontist::Errors::ManifestCouldNotBeFoundError,
              "Manifest file not found: #{path}"
      end

      return unless File.read(path).strip.empty?

      raise Fontist::Errors::ManifestCouldNotBeReadError,
            "Manifest file is empty: #{path}"
    end

    def self.from_hash(data, options = {})
      context = options.delete(:context)
      Fontist.with_context(context) do
        locations = options.delete(:locations) || false
        data, font_options = split_font_options(data) if data.is_a?(Hash)

        model = super
        model.apply_font_options(font_options) if font_options

        # Use performance optimizations for faster manifest compilation
        with_performance_optimizations do
          model.to_response(locations: locations)
        end
      end
    end

    # Enable performance optimizations for manifest compilation
    # This includes:
    # - Read-only mode for indexes (skip index_changed? checks)
    # - Caching of find_styles results to avoid repeated lookups
    def self.with_performance_optimizations
      # Enable read-only mode on all indexes to skip index_changed? checks
      Fontist::Indexes::FontistIndex.instance.read_only_mode
      Fontist::Indexes::UserIndex.instance.read_only_mode
      Fontist::Indexes::SystemIndex.instance.read_only_mode

      # Enable caching for find_styles lookups
      Fontist::SystemFont.enable_find_styles_cache

      yield
    ensure
      # Always restore normal mode after the operation so the read-only flag
      # does not leak across calls and turn the singletons effectively stale.
      Fontist::Indexes::FontistIndex.instance.disable_read_only_mode
      Fontist::Indexes::UserIndex.instance.disable_read_only_mode
      Fontist::Indexes::SystemIndex.instance.disable_read_only_mode
      Fontist::SystemFont.disable_find_styles_cache
    end

    def self.font_class
      ManifestFont
    end

    def fonts_casted
      Array(fonts).map do |font|
        self.class.font_class === font ? font : self.class.font_class.new(font.to_h)
      end
    end

    def install(confirmation: "no", hide_licenses: false, no_progress: false,
location: nil)
      installed_any = false
      fonts_casted.each do |font|
        paths = font.group_paths

        if paths.empty? || font.unsatisfied_by_spec?
          font.install(confirmation: confirmation,
                       hide_licenses: hide_licenses,
                       no_progress: no_progress,
                       location: location)
          installed_any = true
        end
      end
      if installed_any
        Fontist::SystemFont.reset_fontist_font_paths_cache
        Fontist::SystemFont.reset_find_styles_cache
      end
      to_response
    end

    def to_response(locations: false)
      return self if fonts_casted.any?(&:group_paths_empty?) && !locations

      # Use performance optimizations for faster manifest compilation
      self.class.with_performance_optimizations do
        ManifestResponse.new.tap do |response|
          response.fonts = fonts_casted.map do |font|
            font.to_response(locations: locations)
          end
        end
      end
    end

    def to_file(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, to_yaml)
    end
  end
end
