# frozen_string_literal: true

require "fontisan"

module Fontist
  # The Ruby reference tier of the product kernel: the same surfaces
  # {Fontist::Native} and {Fontist::Ffi} expose, computed in pure Ruby. It is
  # the floor (no compiled extension, no cdylib, a worker Ractor) and the
  # implementation the conformance goldens are generated from: every tier
  # must answer identically on the conformance corpus.
  module RubyTier
    INSTANCE_PAIR = /\A([A-Za-z][A-Za-z0-9 ]{2,3})=(-?\d+(\.\d+)?)\z/.freeze

    class << self
      # Canonical CSS number for a style name ("Bold Italic" -> 700), or nil.
      def canonical_for(style_name)
        return nil if style_name.nil?

        words = style_name.to_s.downcase.split
        words.reject! { |word| non_weight_token?(word) }
        canonical = Weights::CANONICAL[words.join(" ")]
        return canonical if canonical

        words.each do |word|
          return Weights::CANONICAL[word] if Weights::CANONICAL.key?(word)
        end
        nil
      end

      # Whether a family-name suffix names a weight and nothing else
      # ("Light" -> true, "Condensed Light" -> false).
      def pure_weight_name(suffix)
        return false if suffix.nil?

        words = suffix.to_s.downcase.split
        words.reject! { |word| non_weight_token?(word) }
        Weights::CANONICAL.key?(words.join(" "))
      end

      # Declared weight per [family_name, type] (both lowercased) from one
      # formula YAML document, as a Fontist::DeclaredWeights.
      def declared_weights_from_yaml(yaml)
        formula = Fontist::Formula.from_yaml(yaml)
        DeclaredWeights.new(
          formula.all_fonts.flat_map(&:styles).select(&:weight)
            .map { |style| [style.family_name, style.type, style.weight] },
        )
      end

      # The three formula indexes built from (relative path, YAML) pairs:
      # the same maps Fontist::Index.rebuild writes to disk, without writing.
      def build_indexes(files, _formulas_dir = nil)
        formulas, unreadable = parse_formulas(files)
        maps = { default_family: Indexes::DefaultFamilyFontIndex,
                 preferred_family: Indexes::PreferredFamilyFontIndex,
                 filename: Indexes::FilenameIndex }.transform_values do |klass|
          index = klass.new
          formulas.each { |formula| index.add_formula(formula) }
          index.entries_hash
        end
        Fontist::Indexes::BuildResult.new(
          default_family: maps.fetch(:default_family),
          preferred_family: maps.fetch(:preferred_family),
          filename: maps.fetch(:filename),
          unreadable: unreadable,
        )
      end

      # Faces a formula's style names resolve to, as [weight, italic,
      # style_index] rows: first style per (italic, weight) tuple, sorted
      # upright first by weight. Mirrors Fontist::Css::Styles.faces.
      def css_faces(names)
        seen = {}
        faces = []
        names.each_with_index do |name, index|
          weight, italic = face_for(name.to_s)
          next unless weight

          key = [italic, weight]
          next if seen[key]

          seen[key] = true
          faces << [weight, italic, index]
        end
        faces.sort_by { |weight, italic, _index| [italic ? 1 : 0, weight] }
      end

      # OS/2.usWeightClass read through fontisan's metadata loader, or nil.
      def file_weight(font_path, font_index: nil)
        return nil unless font_path && File.exist?(font_path)

        font = Fontisan::FontLoader.load(
          font_path,
          font_index: font_index || 0,
          mode: Fontisan::LoadingModes::METADATA,
        )
        os2 = font.table(Fontisan::Constants::OS2_TAG)
        weight = os2&.us_weight_class
        weight&.to_i
      rescue StandardError
        nil
      end

      # Font#weights_for over located font rows: the family's own entries
      # plus typographic-family and pure-weight sibling cuts, variable files
      # rejected, each cut's weight resolved declared > OS/2 > name.
      def weights_for(family, located, declared_rows)
        declared = DeclaredWeights.new(declared_rows)
        entries_for_family(located, family, nil)
          .reject { |row| row[:variable_font] == true }
          .filter_map do |row|
            weight = entry_weight(row, declared)
            next unless weight

            Fontist::WeightCut.new(
              family: row[:family_name], style: style_label(row),
              path: row[:path], weight: weight,
            )
          end
      end

      # ManifestFont's select_located over located rows: static default per
      # label, variable request, or all_variants.
      def select_located(located, spec)
        return located.dup if spec.all_variants

        if spec.variable_requested?
          return per_cut(located).filter_map do |entries|
            entries.find { |row| row[:variable_font] == true } || entries.first
          end
        end

        per_cut(select_static_default_cuts(located)).filter_map(&:first)
      end

      def manifest_select_located(located, spec)
        select_located(located, spec)
      end

      # ManifestFont's group_paths over selected rows: one cut per
      # [style label, weight], first-seen order.
      def group_selected(selected)
        groups = {}
        keys = []
        selected.each do |row|
          key = [style_label(row), cut_weight(row)]
          keys << key unless groups.key?(key)
          (groups[key] ||= []) << row
        end
        keys.map do |label, weight|
          entries = groups[[label, weight]]
          Fontist::ManifestCut.new(
            type: label,
            full_name: entries.first ? entries.first[:full_name] : "",
            weight: weight,
            paths: entries.map { |row| row[:path] },
          )
        end
      end

      def manifest_group_paths(located)
        group_selected(located)
      end

      # ManifestFont's style_paths + group_paths for one manifest entry.
      def manifest_locate(family, styles, located, spec)
        requested = Array(styles).empty? ? [nil] : Array(styles)
        selected = []
        requested.each do |style|
          found = entries_for_family(located, family, style)
          next if found.empty?

          selected.concat(select_located(found, spec))
        end
        group_selected(selected)
      end

      # FontInstaller's satisfy_requested_weights plan
      # (fontist/fontist#591/#607).
      def plan_install(formula_yaml, family, requested, present)
        requested = Array(requested).map(&:to_i)
        present = Array(present).map(&:to_i)
        return Fontist::InstallPlan.new(styles: [], instances: [],
                                        unreachable: []) if requested.empty?

        formula = Fontist::Formula.from_yaml(formula_yaml)
        styles = formula.all_fonts.flat_map(&:styles)
        base = family.to_s.empty? ? formula.name.to_s.downcase : family.to_s.downcase
        missing = requested.reject { |weight| present.include?(weight) }

        named = styles.filter_map do |style|
          weight = style.weight
          next if weight.nil? || !missing.include?(weight) || style.variable_font?

          lowered = style.family_name.to_s.downcase
          next unless lowered == base || lowered.start_with?("#{base} ")

          plan_style(style, weight)
        end
        siblings = styles.filter_map do |style|
          next unless style.weight.nil? && !style.variable_font?

          suffix = instance_suffix(style.family_name, base)
          next unless pure_weight_name(suffix)

          weight = canonical_for(suffix)
          next if weight.nil? || !missing.include?(weight)

          plan_style(style, weight)
        end

        satisfied = named.map(&:weight) + siblings.map(&:weight)
        remaining = missing.reject { |weight| satisfied.include?(weight) }
        variable_styles = styles.select(&:variable_font?)
        instances = []
        unreachable = []
        if variable_styles.empty?
          unreachable = remaining.dup
        else
          remaining.each do |weight|
            variable_styles.each do |style|
              instances << Fontist::InstancingRequest.new(
                family_name: style.family_name, type: style.type,
                font: style.font, source_font: style.source_font,
                weight: weight,
              )
            end
          end
        end
        Fontist::InstallPlan.new(styles: named + siblings,
                                 instances: instances,
                                 unreachable: unreachable)
      end

      # FormatSpec.from_options's normalized fields plus derived predicates.
      def format_spec(options)
        opts = options.to_h.transform_keys(&:to_sym)
        axes = normalized_axes(opts[:variable_axes])
        preference = if opts[:variable]
                       true
                     elsif opts[:static]
                       false
                     end
        prefer_variable = preference.nil? && opts[:prefer_variable] == true
        keep_original = opts.key?(:keep_original) ? opts[:keep_original] == true : true
        view = {
          format: opts[:format]&.to_s,
          variable_axes: axes,
          prefer_variable: prefer_variable,
          variable: preference,
          all_variants: opts[:both] == true,
          prefer_format: opts[:prefer_format]&.to_s,
          transcode_path: opts[:transcode_path]&.to_s,
          keep_original: keep_original,
          collection_index: opts[:collection_index]&.to_i,
          subset_unicodes: opts[:subset_unicodes]&.to_s,
          subset_text: opts[:subset_text]&.to_s,
          instance: opts[:instance]&.to_s,
          weights: Array(opts[:weights]).map(&:to_i),
          fallback_to_original: opts[:fallback_to_original] == true,
        }
        view.merge(
          has_constraints: !!(view[:format] || (axes && axes.any?) ||
            prefer_variable || !view[:variable].nil? ||
            view[:all_variants] || view[:prefer_format]),
          variable_requested: !!(view[:variable] == true ||
            (axes && axes.any?) || prefer_variable),
          static_requested: view[:variable] == false,
          axes: Array(axes),
          subset_requested: !(view[:subset_unicodes].to_s.strip.empty? &&
            view[:subset_text].to_s.empty?),
          instance_requested: !view[:instance].to_s.strip.empty?,
          specific_collection_index: !view[:collection_index].nil?,
        )
      end

      # FontOperations::Instance.parse: "wght=300,wdth=90" => hash.
      def parse_instance_coordinates(instance)
        coords = {}
        instance.to_s.split(",").map(&:strip).reject(&:empty?).each do |pair|
          match = INSTANCE_PAIR.match(pair)
          unless match
            raise Fontist::Errors::InstanceError,
                  "Invalid instance '#{pair}'. Use e.g. wght=300,wdth=90"
          end

          coords[match[1]] = match[2].to_f
        end
        coords
      end

      # ---- discovery, generic families and the scoped policy -----------------
      # (fontist/fontist#706; mirrors fontist-rs env/fontconfig/generic/
      # scoped/fallback and is pinned to them by the conformance goldens)

      # Platform font folders and office folders for the described env.
      def font_dirs(env)
        {
          "font_dirs" => Discovery.font_dirs(env),
          "office_dirs" => Discovery.office_font_dirs(env),
        }
      end

      def generic_family(generic, os = nil, service: [], sans_service: [],
                         own: [], faces: [])
        view(own, faces).generic_family(generic, os || Discovery.current_os,
                                        service, sans_service)
      end

      def scoped_canonical_family(family, own: [], faces: [])
        view(own, faces).canonical_family(family)
      end

      def scoped_has_family(family, own: [], faces: [])
        view(own, faces).has_family?(family)
      end

      def scoped_has_style(family, style, own: [], faces: [])
        view(own, faces).has_style?(family, style)
      end

      def scoped_face(family, style, own: [], faces: [])
        resolved = view(own, faces).face(family, style)
        Fontist::FaceResolution.new(**resolved)
      end

      def scoped_exact_face(family, style, own: [], faces: [])
        view(own, faces).exact_face(family, style)
      end

      def scoped_traits_of(family, style, own: [], faces: [])
        view(own, faces).traits_of(family, style)
      end

      def scoped_linked_style(family, current, bold: nil, italic: nil,
                              own: [], faces: [])
        view(own, faces).linked_style(family, current, bold, italic)
      end

      def scoped_axes(family, style, own: [], faces: [])
        view(own, faces).axes(family, style).map do |axis|
          Fontist::FaceAxis.new(**axis)
        end
      end

      def scoped_substitute_family(family, own: [], faces: [])
        substitute = view(own, faces).substitute_family(family)
        Fontist::SubstituteFamily.new(**substitute)
      end

      def scoped_replacement_face(family, style, characters, own: [],
                                  faces: [], coverage: [])
        view(own, faces).replacement_face(family, style, characters,
                                          coverage)
      end

      def scoped_fallback(char, exclude: nil, language: nil, prefer_sans: nil,
                          own: [], faces: [], coverage: [])
        view(own, faces).fallback_for(char.to_s, exclude, language,
                                      prefer_sans, coverage)
      end

      def scoped_postscript_face(name, own: [], faces: [])
        view(own, faces).postscript_face(name)
      end

      def scoped_families(own: [], faces: [])
        view(own, faces).families
      end

      def scoped_family_infos(own: [], faces: [])
        view(own, faces).family_infos.map do |info|
          Fontist::FamilyInfo.new(**info)
        end
      end

      def scoped_styles(family, own: [], faces: [])
        view(own, faces).styles(family)
      end

      def metric_family_candidates(family)
        Discovery.metric_family_candidates(family)
      end

      # ---- platform listing and incremental catalog reload (#711) ----------
      # (mirrors fontist-rs `platform.rs` and `catalog.rs`; the Ruby
      # reference tier has no native platform binding, so listing is
      # unavailable and contributed by the Rust-backed tiers on macOS and
      # Windows)

      def platform_listing
        Fontist::PlatformListing.new(available: false, fonts: [], files: [])
      end

      def catalog_refresh(dirs: [], files: [], platform: false, previous: [],
                          generation: 0, with_faces: false)
        listing = platform ? platform_listing : nil
        platform_files = listing ? Array(listing.files) : []
        discovered = Discovery.catalog_discover(
          dirs: dirs, files: files, platform_files: platform_files,
        )

        previous_map = {}
        previous_order = []
        Array(previous).each do |file|
          path = file.path.to_s
          key = file.key.to_s
          key = Discovery.catalog_file_key(path) if key.empty?
          stamp = file.stamp
          unless previous_map.key?(key)
            previous_order << key
          end
          previous_map[key] = {
            key: key,
            path: path,
            len: stamp ? stamp.len.to_i : 0,
            modified_ns: stamp ? KernelSurface.time_to_ns(stamp.modified) : nil,
            faces: Array(file.faces),
          }
        end

        next_files = []
        added = []
        changed = []
        discovered.each do |found|
          old = previous_map.delete(found[:key])
          if old && old[:len] == found[:len] &&
             old[:modified_ns] == found[:modified_ns] &&
             old[:path] == found[:path]
            next_files << found.merge(faces: old[:faces])
          else
            faces = with_faces ? [{ path: found[:path] }] : []
            entry = found.merge(faces: faces)
            (old ? changed : added) << entry
            next_files << entry
          end
        end
        removed = previous_order.filter_map { |key| previous_map.delete(key) }

        delta = !added.empty? || !changed.empty? || !removed.empty?
        generation = delta ? generation.to_i + 1 : generation.to_i

        KernelSurface.catalog_snapshot(
          "generation" => generation,
          "platform_available" => listing ? listing.available? : false,
          "files" => next_files.map { |row| catalog_file_wire(row) },
          "added" => added.map { |row| catalog_file_wire(row) },
          "changed" => changed.map { |row| catalog_file_wire(row) },
          "removed" => removed.map { |row| catalog_file_wire(row) },
        )
      end

      private

      def catalog_file_wire(row)
        {
          "key" => row[:key].to_s,
          "path" => row[:path].to_s,
          "len" => row[:len].to_i,
          "modified_ns" => row[:modified_ns],
          "faces" => Array(row[:faces]).map do |face|
            if face.is_a?(Hash) && face.key?("path")
              face
            else
              KernelSurface.wire_located(face)
            end
          end,
        }
      end

      def view(own, faces)
        ScopedPolicy::View.new(own, faces)
      end

      def non_weight_token?(word)
        Weights::NON_WEIGHT_TOKENS.include?(word)
      end

      # [weight, italic] for a style name, or nil when its name is not in
      # the fixed table (Fontist::Css::Styles::WEIGHTS).
      def face_for(name)
        base = name.gsub(/italic|oblique/i, "").downcase.gsub(/[\s_-]+/, "")
        weight = Css::Styles::WEIGHTS[base.empty? ? "regular" : base]
        return unless weight

        [weight, name.match?(/italic|oblique/i)]
      end

      def parse_formulas(files)
        formulas = []
        unreadable = []
        files.each do |path, yaml|
          begin
            formula = Fontist::Formula.from_yaml(yaml)
          rescue StandardError => e
            unreadable << [path.to_s, e.message]
            next
          end
          formula.path = path.to_s
          formulas << formula
        end
        [formulas, unreadable]
      end

      def normalized_axes(value)
        case value
        when nil then nil
        when Array then value.map(&:to_s)
        else value.to_s.split(",").filter_map(&:strip)
        end
      end

      def casecmp_eq(left, right)
        left.to_s.downcase == right.to_s.downcase
      end

      def find_styles(located, font, style)
        key = font.to_s.downcase
        located.select do |row|
          row[:family_name].to_s.downcase == key &&
            (style.nil? || casecmp_eq(row[:type], style))
        end
      end

      def typographic_family_cuts(located, font, style)
        located.select do |row|
          preferred = row[:preferred_family_name]
          !preferred.nil? && casecmp_eq(preferred, font) &&
            (style.nil? || casecmp_eq(row[:type], style))
        end
      end

      def sibling_family_cuts(located, font, style)
        prefix = "#{font.to_s.downcase} "
        located.select do |row|
          family = row[:family_name].to_s.downcase
          suffix = family.start_with?(prefix) ? family[prefix.length..] : nil
          !suffix.nil? && pure_weight_name(suffix) &&
            (style.nil? || casecmp_eq(row[:type], style))
        end
      end

      def entries_for_family(located, font, style = nil)
        out = []
        seen = {}
        (find_styles(located, font, style) +
          typographic_family_cuts(located, font, style) +
          sibling_family_cuts(located, font, style)).each do |row|
          key = [row[:path], row[:collection_index]]
          next if seen[key]

          seen[key] = true
          out << row
        end
        out
      end

      def weight_folded_into_family?(row)
        preferred = row[:preferred_family_name]
        !preferred.nil? && !casecmp_eq(preferred, row[:family_name])
      end

      def style_label(row)
        if weight_folded_into_family?(row) && row[:preferred_subfamily_name]
          row[:preferred_subfamily_name]
        else
          row[:type].to_s
        end
      end

      def entry_weight(row, declared)
        if weight_folded_into_family?(row)
          file_weight(row[:path], font_index: row[:collection_index]) ||
            canonical_for(style_label(row))
        else
          declared_weight = declared.for(row[:family_name], row[:type])
          declared_weight ||
            file_weight(row[:path], font_index: row[:collection_index]) ||
            canonical_for(row[:type])
        end
      end

      def cut_weight(row)
        file_weight(row[:path], font_index: row[:collection_index]) ||
          canonical_for(style_label(row))
      end

      def select_static_default_cuts(located)
        static_labels = located
          .reject { |row| row[:variable_font] == true }
          .map { |row| style_label(row) }
        located.reject do |row|
          row[:variable_font] == true && static_labels.include?(style_label(row))
        end
      end

      def per_cut(located)
        groups = {}
        keys = []
        located.each do |row|
          key = [style_label(row), cut_weight(row)]
          keys << key unless groups.key?(key)
          (groups[key] ||= []) << row
        end
        keys.map { |key| groups[key] }
      end

      def plan_style(style, weight)
        Fontist::PlanStyle.new(
          family_name: style.family_name, type: style.type,
          font: style.font, source_font: style.source_font, weight: weight,
        )
      end

      def instance_suffix(family_name, base)
        base = base.to_s.downcase
        prefix = base.end_with?(" ") ? base : "#{base} "
        lowered = family_name.to_s.downcase
        lowered.start_with?(prefix) ? lowered[prefix.length..] : lowered
      end
    end
  end
end
