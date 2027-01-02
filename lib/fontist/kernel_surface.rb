# frozen_string_literal: true

module Fontist
  # The Ruby-side surface of the Rust-backed kernel tiers (`:native` magnus
  # extension, `:ffi` C ABI cdylib). Each tier supplies only the transport
  # (`kernel_json_call(op, json) -> json`); the operation numbers, JSON
  # payloads and typed result objects live here so both tiers cannot drift.
  # `Fontist::RubyTier` implements the same methods in pure Ruby and the
  # conformance goldens pin all three to identical answers.
  module KernelSurface
    # Raised by a tier transport when the kernel reports an error.
    class CallError < StandardError; end

    OPERATIONS = RactorSupport.deep_freeze(
      {
        canonical_for: 1,
        pure_weight_name: 2,
        declared_weights_from_yaml: 3,
        build_indexes: 4,
        css_faces: 5,
        file_weight: 6,
        weights_for: 7,
        manifest_locate: 8,
        manifest_select_located: 9,
        manifest_group_paths: 10,
        plan_install: 11,
        format_spec: 12,
        parse_instance_coordinates: 13,
        font_dirs: 14,
        generic_family: 15,
        scoped_canonical_family: 16,
        scoped_has_style: 17,
        scoped_face: 18,
        scoped_exact_face: 19,
        scoped_traits_of: 20,
        scoped_linked_style: 21,
        scoped_axes: 22,
        scoped_substitute_family: 23,
        scoped_replacement_face: 24,
        scoped_fallback: 25,
        scoped_postscript_face: 26,
        scoped_families: 27,
        scoped_family_infos: 28,
        scoped_styles: 29,
        metric_family_candidates: 30,
        scoped_has_family: 31,
        platform_listing: 32,
        catalog_refresh: 33,
      },
    )

    # The optional face-trait fields of a located row (index format v5;
    # fontist/fontist#706). Only present in the wire shape when set, so the
    # older operations' payloads are unchanged.
    OPTIONAL_LOCATED_FIELDS = RactorSupport.deep_freeze(
      %i[wws_family_name wws_subfamily_name family_aliases style_aliases
         postscript_name kind font_class group native_name weight italic
         axis_facts],
    )

    # The FormatSpec model attributes (the derived predicates are view-only).
    FORMAT_SPEC_ATTRIBUTES = RactorSupport.deep_freeze(
      %i[format variable_axes prefer_variable variable all_variants
         prefer_format transcode_path keep_original collection_index
         weights subset_unicodes subset_text instance fallback_to_original],
    )

    class << self
      # A Ruby-facing located row (symbol keys) from an indexed font object.
      def located_row(entry)
        row = {
          path: entry.path.to_s,
          full_name: entry.full_name.to_s,
          family_name: entry.family_name.to_s,
          type: entry.type.to_s,
          preferred_family_name: entry.preferred_family_name,
          preferred_subfamily_name: entry.preferred_subfamily_name,
          collection_index: entry.collection_index,
          variable_font: entry.variable_font == true,
          variable_axes: Array(entry.variable_axes).map(&:to_s),
          format: entry.format,
        }
        # Worker Ractor snapshots (Fontist::Indexes::SnapshotCollection::Entry)
        # carry the base fields only; the optional index-format-v5 face traits
        # are present on SystemIndexFont.
        return row unless entry.respond_to?(:wws_family_name)

        row[:wws_family_name] = entry.wws_family_name unless entry.wws_family_name.nil?
        row[:wws_subfamily_name] = entry.wws_subfamily_name unless entry.wws_subfamily_name.nil?
        row[:family_aliases] = Array(entry.family_aliases).map(&:to_s) if entry.family_aliases&.any?
        row[:style_aliases] = Array(entry.style_aliases).map(&:to_s) if entry.style_aliases&.any?
        row[:postscript_name] = entry.postscript_name unless entry.postscript_name.nil?
        row[:kind] = entry.kind unless entry.kind.nil?
        row[:font_class] = entry.font_class unless entry.font_class.nil?
        row[:group] = entry.group unless entry.group.nil?
        row[:native_name] = entry.native_name unless entry.native_name.nil?
        row[:weight] = entry.weight unless entry.weight.nil?
        row[:italic] = entry.italic unless entry.italic.nil?
        if entry.axis_facts&.any?
          row[:axis_facts] = entry.axis_facts.map do |axis|
            {
              tag: axis.tag.to_s,
              name: axis.name.to_s,
              min: axis.min.to_f,
              default: axis.default.to_f,
              max: axis.max.to_f,
            }
          end
        end
        row
      end

      # The JSON wire shape of a Ruby-facing located row.
      def wire_located(row)
        wire = {
          "path" => row[:path].to_s,
          "full_name" => row[:full_name].to_s,
          "family_name" => row[:family_name].to_s,
          "type" => row[:type].to_s,
          "preferred_family_name" => row[:preferred_family_name],
          "preferred_subfamily_name" => row[:preferred_subfamily_name],
          "collection_index" => row[:collection_index],
          "variable_font" => row[:variable_font] == true,
          "variable_axes" => Array(row[:variable_axes]).map(&:to_s),
          "format" => row[:format],
        }
        OPTIONAL_LOCATED_FIELDS.each do |field|
          value = row[field]
          next if value.nil?
          next if value.respond_to?(:empty?) && value.empty?

          wire[field.to_s] = case field
                             when :family_aliases, :style_aliases
                               Array(value).map(&:to_s)
                             when :axis_facts
                               Array(value).map { |axis| wire_axis(axis) }
                             else
                               value
                             end
        end
        wire
      end

      # A Ruby-facing located row from the wire shape.
      def unwire_located(hash)
        row = {
          path: hash.fetch("path"),
          full_name: hash.fetch("full_name", ""),
          family_name: hash.fetch("family_name", ""),
          type: hash.fetch("type", ""),
          preferred_family_name: hash["preferred_family_name"],
          preferred_subfamily_name: hash["preferred_subfamily_name"],
          collection_index: hash["collection_index"],
          variable_font: hash["variable_font"] == true,
          variable_axes: Array(hash["variable_axes"]),
          format: hash["format"],
        }
        OPTIONAL_LOCATED_FIELDS.each do |field|
          key = field.to_s
          next unless hash.key?(key)

          value = hash[key]
          row[field] = case field
                       when :family_aliases, :style_aliases
                         Array(value).map(&:to_s)
                       when :axis_facts
                         Array(value).map { |axis| unwire_axis(axis) }
                       else
                         value
                       end
        end
        row
      end

      def wire_axis(axis)
        {
          "tag" => (axis[:tag] || axis["tag"]).to_s,
          "name" => (axis[:name] || axis["name"] || axis[:tag] || axis["tag"]).to_s,
          "min" => (axis[:min] || axis["min"] || 0).to_f,
          "default" => (axis[:default] || axis["default"] || 0).to_f,
          "max" => (axis[:max] || axis["max"] || 0).to_f,
        }
      end

      def unwire_axis(axis)
        {
          tag: axis.fetch("tag", "").to_s,
          name: axis.fetch("name", "").to_s,
          min: axis.fetch("min", 0).to_f,
          default: axis.fetch("default", 0).to_f,
          max: axis.fetch("max", 0).to_f,
        }
      end

      def face_axis(axis)
        Fontist::FaceAxis.new(
          tag: axis.fetch("tag", "").to_s,
          name: axis.fetch("name", "").to_s,
          min: axis.fetch("min", 0).to_f,
          default: axis.fetch("default", 0).to_f,
          max: axis.fetch("max", 0).to_f,
        )
      end

      def face_resolution(hash)
        Fontist::FaceResolution.new(
          face: unwire_located(hash.fetch("face")),
          requested_family: hash.fetch("requested_family"),
          requested_style: hash.fetch("requested_style"),
          original_missing: hash.fetch("original_missing"),
          substituted: hash.fetch("substituted"),
          fallback: hash.fetch("fallback"),
          exact_family: hash.fetch("exact_family"),
          exact_style: hash.fetch("exact_style"),
        )
      end

      def family_info(hash)
        Fontist::FamilyInfo.new(
          family: hash.fetch("family"),
          group: hash.fetch("group"),
          native: hash["native"],
        )
      end

      # The JSON wire shape of an env Hash for the discovery op.
      def env_payload(env)
        opts = (env || {}).to_h.transform_keys(&:to_sym)
        {
          "os" => opts[:os]&.to_s,
          "root" => opts[:root]&.to_s,
          "home" => opts[:home]&.to_s,
          "xdg_data_home" => opts[:xdg_data_home]&.to_s,
          "xdg_data_dirs" => opts[:xdg_data_dirs]&.to_s,
          "xdg_config_home" => opts[:xdg_config_home]&.to_s,
          "fontconfig_file" => opts[:fontconfig_file]&.to_s,
          "fontconfig_path" => opts[:fontconfig_path]&.to_s,
          "flatpak" => opts[:flatpak] == true,
          "windir" => opts[:windir]&.to_s,
          "local_app_data" => opts[:local_app_data]&.to_s,
        }
      end

      # The `own` / `faces` half of a scoped request.
      def scoped_payload(own, faces)
        {
          "own" => Array(own).map { |row| wire_located(row) },
          "faces" => Array(faces).map { |row| wire_located(row) },
        }
      end

      def coverage_payload(coverage)
        Array(coverage).map do |path, index, ranges|
          [path.to_s, index, Array(ranges).map { |a, b| [a.to_i, b.to_i] }]
        end
      end

      # The FormatSpec model as the kernel's SpecFields JSON.
      def spec_fields(spec)
        {
          "format" => spec.format,
          "variable_axes" => spec.variable_axes.nil? ? nil : Array(spec.variable_axes),
          "prefer_variable" => spec.prefer_variable == true,
          "variable" => spec.variable,
          "all_variants" => spec.all_variants == true,
          "prefer_format" => spec.prefer_format,
          "transcode_path" => spec.transcode_path,
          "keep_original" => spec.keep_original.nil? ? true : spec.keep_original == true,
          "collection_index" => spec.collection_index,
          "subset_unicodes" => spec.subset_unicodes,
          "subset_text" => spec.subset_text,
          "instance" => spec.instance,
          "weights" => Array(spec.weights).map(&:to_i),
          "fallback_to_original" => spec.fallback_to_original == true,
        }
      end

      # The options hash `FormatSpec.from_options` receives, as the kernel's
      # FormatSpecOptions JSON.
      def option_payload(options)
        opts = options.to_h.transform_keys(&:to_sym)
        axes = opts[:variable_axes]
        {
          "format" => opts[:format]&.to_s,
          "variable_axes" => case axes
                             when nil then nil
                             when Array then axes.map(&:to_s)
                             else axes.to_s
                             end,
          "prefer_variable" => opts[:prefer_variable] == true,
          "variable" => opts[:variable] == true,
          "static_only" => opts[:static] == true,
          "both" => opts[:both] == true,
          "prefer_format" => opts[:prefer_format]&.to_s,
          "transcode_path" => opts[:transcode_path]&.to_s,
          "keep_original" => opts.key?(:keep_original) ? opts[:keep_original] == true : nil,
          "collection_index" => opts[:collection_index]&.to_i,
          "weights" => opts[:weights]&.map(&:to_i),
          "subset_unicodes" => opts[:subset_unicodes]&.to_s,
          "subset_text" => opts[:subset_text]&.to_s,
          "instance" => opts[:instance]&.to_s,
          "fallback_to_original" => opts[:fallback_to_original] == true,
        }
      end

      def weight_cut(row)
        Fontist::WeightCut.new(
          family: row.fetch("family"),
          style: row.fetch("style"),
          path: row.fetch("path"),
          weight: row.fetch("weight"),
        )
      end

      def manifest_cut(row)
        Fontist::ManifestCut.new(
          type: row.fetch("type"),
          full_name: row.fetch("full_name"),
          weight: row["weight"],
          paths: Array(row.fetch("paths")),
        )
      end

      # Nanoseconds since the Unix epoch for a Time stamp, or nil. Matches
      # fontist-rs `FileStamp.modified` over the wire.
      def time_to_ns(time)
        return nil if time.nil?

        (time.to_r * 1_000_000_000).to_i
      end

      # A Time from nanoseconds since the Unix epoch, or nil.
      def ns_to_time(nanoseconds)
        return nil if nanoseconds.nil?

        Time.at(Rational(nanoseconds.to_i, 1_000_000_000)).utc
      end

      # The wire shape of a {Fontist::CatalogFile} for `catalog_refresh`.
      def catalog_file_payload(file)
        stamp = file.stamp || Fontist::FileStamp.new(len: 0, modified: nil)
        {
          "key" => file.key.to_s,
          "path" => file.path.to_s,
          "len" => stamp.len.to_i,
          "modified_ns" => time_to_ns(stamp.modified),
          "faces" => Array(file.faces).map { |row| wire_located(row) },
        }
      end

      # A {Fontist::CatalogFile} from the wire shape.
      def catalog_file(row)
        Fontist::CatalogFile.new(
          key: row.fetch("key", "").to_s,
          path: row.fetch("path").to_s,
          stamp: Fontist::FileStamp.new(
            len: row.fetch("len", 0).to_i,
            modified: ns_to_time(row["modified_ns"]),
          ),
          faces: Array(row["faces"]).map { |face| unwire_located(face) },
        )
      end

      # A {Fontist::CatalogSnapshot} from the `catalog_refresh` wire shape.
      def catalog_snapshot(result)
        Fontist::CatalogSnapshot.new(
          generation: result.fetch("generation", 0).to_i,
          platform_available: result["platform_available"] == true,
          files: Array(result["files"]).map { |row| catalog_file(row) },
          added: Array(result["added"]).map { |row| catalog_file(row) },
          changed: Array(result["changed"]).map { |row| catalog_file(row) },
          removed: Array(result["removed"]).map { |row| catalog_file(row) },
        )
      end
    end

    def canonical_for(style_name)
      kernel_call(:canonical_for, style_name.to_s)
    end

    def pure_weight_name(suffix)
      kernel_call(:pure_weight_name, suffix.to_s)
    end

    def declared_weights_from_yaml(yaml)
      Fontist::DeclaredWeights.new(
        kernel_call(:declared_weights_from_yaml, yaml.to_s),
      )
    end

    def build_indexes(files, formulas_dir)
      result = kernel_call(
        :build_indexes,
        "files" => files.map { |path, yaml| [path.to_s, yaml.to_s] },
        "formulas_dir" => formulas_dir.to_s,
      )
      Fontist::Indexes::BuildResult.new(
        default_family: result.fetch("default_family").to_h,
        preferred_family: result.fetch("preferred_family").to_h,
        filename: result.fetch("filename").to_h,
        unreadable: result.fetch("unreadable"),
      )
    end

    def css_faces(names)
      kernel_call(:css_faces, names.map(&:to_s))
    end

    def file_weight(font_path, font_index: nil)
      kernel_call(:file_weight,
                  "path" => font_path.to_s,
                  "font_index" => font_index)
    end

    def weights_for(family, located, declared)
      rows = kernel_call(
        :weights_for,
        "family" => family.to_s,
        "located" => located.map { |row| KernelSurface.wire_located(row) },
        "declared" => declared.map do |entry|
          [entry[0].to_s, entry[1].to_s, entry[2].to_i]
        end,
      )
      rows.map { |row| KernelSurface.weight_cut(row) }
    end
    def manifest_locate(family, styles, located, spec)
      rows = kernel_call(
        :manifest_locate,
        "family" => family.to_s,
        "styles" => Array(styles).map(&:to_s),
        "located" => located.map { |row| KernelSurface.wire_located(row) },
        "spec" => KernelSurface.spec_fields(spec),
      )
      rows.map { |row| KernelSurface.manifest_cut(row) }
    end

    def manifest_select_located(located, spec)
      kernel_call(
        :manifest_select_located,
        "located" => located.map { |row| KernelSurface.wire_located(row) },
        "spec" => KernelSurface.spec_fields(spec),
      ).map { |row| KernelSurface.unwire_located(row) }
    end

    def manifest_group_paths(located)
      kernel_call(
        :manifest_group_paths,
        "located" => located.map { |row| KernelSurface.wire_located(row) },
      ).map { |row| KernelSurface.manifest_cut(row) }
    end

    def plan_install(formula_yaml, family, requested, present)
      result = kernel_call(
        :plan_install,
        "formula" => formula_yaml.to_s,
        "family" => family.to_s,
        "requested" => Array(requested).map(&:to_i),
        "present" => Array(present).map(&:to_i),
      )
      Fontist::InstallPlan.new(
        styles: Array(result["styles"]).map do |style|
          Fontist::PlanStyle.new(
            family_name: style["family_name"],
            type: style["type"],
            font: style["font"],
            source_font: style["source_font"],
            weight: style["weight"],
          )
        end,
        instances: Array(result["instances"]).map do |request|
          Fontist::InstancingRequest.new(
            family_name: request["family_name"],
            type: request["type"],
            font: request["font"],
            source_font: request["source_font"],
            weight: request["weight"],
          )
        end,
        unreachable: Array(result["unreachable"]),
      )
    end

    def format_spec(options)
      result = kernel_call(:format_spec,
                           "options" => KernelSurface.option_payload(options))
      result.to_h { |key, value| [key.to_sym, value] }
    end

    def parse_instance_coordinates(instance)
      kernel_call(:parse_instance_coordinates, instance.to_s).to_h
    rescue CallError => e
      raise Fontist::Errors::InstanceError, e.message
    end

    # The platform font folders and office folders for `env`
    # (`{"font_dirs" => [...], "office_dirs" => [...]}`).
    def font_dirs(env)
      kernel_call(:font_dirs, KernelSurface.env_payload(env))
    end

    def generic_family(generic, os = nil, service: [], sans_service: [],
                       own: [], faces: [])
      kernel_call(
        :generic_family,
        KernelSurface.scoped_payload(own, faces).merge(
          "generic" => generic.to_s,
          "os" => os&.to_s,
          "service" => Array(service).map(&:to_s),
          "sans_service" => Array(sans_service).map(&:to_s),
        ),
      )
    end

    def scoped_canonical_family(family, own: [], faces: [])
      kernel_call(:scoped_canonical_family,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s,
                  ))
    end

    def scoped_has_family(family, own: [], faces: [])
      kernel_call(:scoped_has_family,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s,
                  ))
    end

    def scoped_has_style(family, style, own: [], faces: [])
      kernel_call(:scoped_has_style,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s, "style" => style.to_s,
                  ))
    end

    def scoped_face(family, style, own: [], faces: [])
      result = kernel_call(:scoped_face,
                           KernelSurface.scoped_payload(own, faces).merge(
                             "family" => family.to_s, "style" => style.to_s,
                           ))
      KernelSurface.face_resolution(result)
    end

    def scoped_exact_face(family, style, own: [], faces: [])
      result = kernel_call(:scoped_exact_face,
                           KernelSurface.scoped_payload(own, faces).merge(
                             "family" => family.to_s, "style" => style.to_s,
                           ))
      result.nil? ? nil : KernelSurface.unwire_located(result)
    end

    def scoped_traits_of(family, style, own: [], faces: [])
      kernel_call(:scoped_traits_of,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s, "style" => style.to_s,
                  ))
    end

    def scoped_linked_style(family, current, bold: nil, italic: nil,
                            own: [], faces: [])
      kernel_call(:scoped_linked_style,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s, "current" => current.to_s,
                    "bold" => bold, "italic" => italic,
                  ))
    end

    def scoped_axes(family, style, own: [], faces: [])
      kernel_call(:scoped_axes,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s, "style" => style.to_s,
                  )).map { |axis| KernelSurface.face_axis(axis) }
    end

    def scoped_substitute_family(family, own: [], faces: [])
      result = kernel_call(:scoped_substitute_family,
                           KernelSurface.scoped_payload(own, faces).merge(
                             "family" => family.to_s,
                           ))
      Fontist::SubstituteFamily.new(
        family: result.fetch("family"),
        original: result.fetch("original"),
        original_missing: result.fetch("original_missing"),
      )
    end

    def scoped_replacement_face(family, style, characters, own: [],
                                faces: [], coverage: [])
      result = kernel_call(
        :scoped_replacement_face,
        KernelSurface.scoped_payload(own, faces).merge(
          "family" => family.to_s, "style" => style.to_s,
          "characters" => characters.to_s,
          "coverage" => KernelSurface.coverage_payload(coverage),
        ),
      )
      KernelSurface.unwire_located(result)
    end

    def scoped_fallback(char, exclude: nil, language: nil, prefer_sans: nil,
                        own: [], faces: [], coverage: [])
      result = kernel_call(
        :scoped_fallback,
        KernelSurface.scoped_payload(own, faces).merge(
          "c" => char.to_s,
          "exclude" => exclude.nil? ? nil : [exclude[0].to_s, exclude[1]],
          "language" => language,
          "prefer_sans" => prefer_sans,
          "coverage" => KernelSurface.coverage_payload(coverage),
        ),
      )
      result.nil? ? nil : KernelSurface.unwire_located(result)
    end

    def scoped_postscript_face(name, own: [], faces: [])
      kernel_call(:scoped_postscript_face,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "name" => name.to_s,
                  ))
    end

    def scoped_families(own: [], faces: [])
      kernel_call(:scoped_families,
                  KernelSurface.scoped_payload(own, faces))
    end

    def scoped_family_infos(own: [], faces: [])
      kernel_call(:scoped_family_infos,
                  KernelSurface.scoped_payload(own, faces))
        .map { |info| KernelSurface.family_info(info) }
    end

    def scoped_styles(family, own: [], faces: [])
      kernel_call(:scoped_styles,
                  KernelSurface.scoped_payload(own, faces).merge(
                    "family" => family.to_s,
                  ))
    end

    def metric_family_candidates(family)
      kernel_call(:metric_family_candidates, "family" => family.to_s)
    end

    # The platform font service's available fonts (CoreText on macOS,
    # DirectWrite/GDI/registry on Windows). A tier without a native platform
    # listing source answers `available: false` with empty lists.
    def platform_listing
      result = kernel_call(:platform_listing, {})
      Fontist::PlatformListing.new(
        available: result["available"] == true,
        fonts: Array(result["fonts"]).map { |row| KernelSurface.unwire_located(row) },
        files: Array(result["files"]).map(&:to_s),
      )
    end

    # One incremental catalog scan/reload: discover `dirs`, explicit `files`
    # and (when `platform`) the platform-listed files, then return the delta
    # against `previous` (the tracked files of the last refresh) and the new
    # snapshot. Mirrors fontist-rs `FontCatalog::refresh`.
    def catalog_refresh(dirs: [], files: [], platform: false, previous: [],
                        generation: 0, with_faces: false)
      payload = {
        "dirs" => Array(dirs).map(&:to_s),
        "files" => Array(files).map(&:to_s),
        "platform" => platform == true,
        "previous" => Array(previous).map do |file|
          KernelSurface.catalog_file_payload(file)
        end,
        "generation" => generation.to_i,
        "with_faces" => with_faces == true,
      }
      KernelSurface.catalog_snapshot(kernel_call(:catalog_refresh, payload))
    end

    private

    def kernel_call(operation, payload)
      input = Fontist::JSON.dump(payload)
      output = kernel_json_call(OPERATIONS.fetch(operation), input)
      Fontist::JSON.parse(output)
    end
  end
end
