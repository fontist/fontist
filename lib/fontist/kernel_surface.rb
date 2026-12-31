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
      },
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
        {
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
      end

      # The JSON wire shape of a Ruby-facing located row.
      def wire_located(row)
        {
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
      end

      # A Ruby-facing located row from the wire shape.
      def unwire_located(hash)
        {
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

    private

    def kernel_call(operation, payload)
      input = Fontist::JSON.dump(payload)
      output = kernel_json_call(OPERATIONS.fetch(operation), input)
      Fontist::JSON.parse(output)
    end
  end
end
