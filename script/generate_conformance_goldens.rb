#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates the product-kernel conformance goldens from the Ruby reference
# tier (Fontist::RubyTier) over a formula corpus and the shared case inputs
# in spec/support/conformance_corpus.rb. The goldens are
# implementation-independent: every tier (ruby, native magnus extension, ffi
# C ABI cdylib) and every language face must reproduce them byte for byte
# (compared as data).
#
#   bundle exec ruby -Ilib script/generate_conformance_goldens.rb \
#     [CORPUS_DIR] [OUT_JSON]
#
# Defaults: spec/fixtures/conformance/formulas -> spec/fixtures/conformance/goldens.json
require "json"
require "pathname"
require "fontist"
require File.expand_path("../spec/support/conformance_corpus", __dir__)

module ConformanceGoldens
  DEFAULT_CORPUS = File.expand_path("../spec/fixtures/conformance/formulas", __dir__)
  DEFAULT_OUT = File.expand_path("../spec/fixtures/conformance/goldens.json", __dir__)

  module_function

  # Sorted relative path => YAML, the corpus's deterministic input order.
  def corpus_files(dir)
    root = Pathname.new(dir)
    Dir[root.join("**/*.yml").to_s].sort.map do |path|
      [Pathname.new(path).relative_path_from(root).to_s, File.read(path)]
    end
  end

  def style_names(yaml)
    formula = Fontist::Formula.from_yaml(yaml)
    formula.all_fonts.flat_map(&:styles)
      .map { |style| (style.preferred_type || style.type).to_s }
  end

  # Every family-name suffix the corpus's families produce, plus the
  # canonical keyword table and the non-weight cases.
  def weight_suffixes(files)
    suffixes = []
    files.each do |_path, yaml|
      formula = Fontist::Formula.from_yaml(yaml)
      formula.all_fonts.each do |font|
        name = font.name.to_s
        tokens = name.split
        (0...tokens.size).each { |i| suffixes << tokens[i..].join(" ") }
        font.styles.each do |style|
          family = style.family_name.to_s
          family_tokens = family.split
          (0...family_tokens.size).each do |i|
            suffixes << family_tokens[i..].join(" ")
          end
        end
      end
    end
    suffixes.concat(Fontist::Weights::CANONICAL.keys)
    suffixes.concat(%w[Condensed Light Italic Oblique Book Text])
    suffixes.map(&:strip).reject(&:empty?).uniq.sort
  end

  def build(corpus_dir)
    files = corpus_files(corpus_dir)
    names = files.flat_map { |_path, yaml| style_names(yaml) }.uniq.sort

    {
      "schema" => 2,
      "corpus" => "spec/fixtures/conformance/formulas",
      "formulas" => files.map(&:first),
      "canonical_for" => names.to_h do |name|
        [name, Fontist::RubyTier.canonical_for(name)]
      end,
      "pure_weight_name" => weight_suffixes(files).to_h do |suffix|
        [suffix, Fontist::RubyTier.pure_weight_name(suffix)]
      end,
      "declared_weights" => files.to_h do |path, yaml|
        [path, declared_rows(yaml)]
      end,
      "css_faces" => files.to_h do |path, yaml|
        [path, Fontist::RubyTier.css_faces(style_names(yaml))]
      end,
      "indexes" => index_goldens(files),
      "file_weight" => file_weight_goldens,
      "weights_for" => weights_for_goldens,
      "manifest" => manifest_goldens,
      "manifest_select_located" => manifest_select_goldens,
      "manifest_group_paths" => manifest_group_goldens,
      "plan_install" => plan_install_goldens,
      "format_spec" => format_spec_goldens,
      "instance_coordinates" => instance_coordinate_goldens,
      "font_dirs" => font_dirs_goldens,
      "generic_family" => generic_family_goldens,
      "scoped_canonical_family" => scoped_canonical_goldens,
      "scoped_has_family" => scoped_has_family_goldens,
      "scoped_has_style" => scoped_has_style_goldens,
      "scoped_face" => scoped_face_goldens,
      "scoped_exact_face" => scoped_exact_face_goldens,
      "scoped_traits_of" => scoped_traits_goldens,
      "scoped_linked_style" => scoped_linked_goldens,
      "scoped_axes" => scoped_axes_goldens,
      "scoped_substitute_family" => scoped_substitute_goldens,
      "scoped_replacement_face" => scoped_replacement_goldens,
      "scoped_fallback" => scoped_fallback_goldens,
      "scoped_postscript_face" => scoped_postscript_goldens,
      "scoped_families" => scoped_families_goldens,
      "scoped_family_infos" => scoped_family_infos_goldens,
      "scoped_styles" => scoped_styles_goldens,
      "metric_family_candidates" => metric_candidate_goldens,
    }
  end

  def declared_rows(yaml)
    Fontist::RubyTier.declared_weights_from_yaml(yaml).entries.map do |entry|
      [entry.family_name, entry.style_type, entry.weight]
    end
  end

  def index_goldens(files)
    result = Fontist::RubyTier.build_indexes(files, "")
    {
      "default_family" => result.default_family.to_a,
      "preferred_family" => result.preferred_family.to_a,
      "filename" => result.filename.to_a,
      "unreadable" => result.unreadable.map { |entry| [entry.path, entry.message] },
    }
  end

  def file_weight_goldens
    ConformanceCorpus.file_weight_cases.map do |path, font_index|
      {
        "path" => path,
        "font_index" => font_index,
        "weight" => Fontist::RubyTier.file_weight(path, font_index: font_index),
      }
    end
  end

  def weights_for_goldens
    ConformanceCorpus.weights_for_cases.to_h do |c|
      cuts = Fontist::RubyTier.weights_for(c[:family], c[:located], c[:declared])
      [c[:name], cuts.map { |cut| [cut.family, cut.style, cut.path, cut.weight] }]
    end
  end

  def manifest_goldens
    ConformanceCorpus.manifest_cases.to_h do |c|
      cuts = Fontist::RubyTier.manifest_locate(
        c[:family], c[:styles], c[:located], ConformanceCorpus.spec(c[:spec])
      )
      [c[:name], cuts.map do |cut|
        { "type" => cut.type, "full_name" => cut.full_name,
          "weight" => cut.weight, "paths" => cut.paths }
      end]
    end
  end

  def manifest_select_goldens
    ConformanceCorpus.manifest_select_cases.to_h do |c|
      spec = ConformanceCorpus.spec(c[:spec])
      selected = Fontist::RubyTier.manifest_select_located(c[:located], spec)
      [c[:name], selected.map { |row| row.transform_keys(&:to_s) }]
    end
  end

  def manifest_group_goldens
    ConformanceCorpus.manifest_select_cases.to_h do |c|
      spec = ConformanceCorpus.spec(c[:spec])
      selected = Fontist::RubyTier.manifest_select_located(c[:located], spec)
      cuts = Fontist::RubyTier.manifest_group_paths(selected)
      [c[:name], cuts.map do |cut|
        { "type" => cut.type, "full_name" => cut.full_name,
          "weight" => cut.weight, "paths" => cut.paths }
      end]
    end
  end

  def plan_install_goldens
    ConformanceCorpus.plan_install_cases.to_h do |c|
      plan = Fontist::RubyTier.plan_install(
        c[:formula], c[:family], c[:requested], c[:present]
      )
      [c[:name], {
        "styles" => plan.styles.map do |style|
          { "family_name" => style.family_name, "type" => style.type,
            "font" => style.font, "source_font" => style.source_font,
            "weight" => style.weight }
        end,
        "instances" => plan.instances.map do |request|
          { "family_name" => request.family_name, "type" => request.type,
            "font" => request.font, "source_font" => request.source_font,
            "weight" => request.weight }
        end,
        "unreachable" => plan.unreachable,
      }]
    end
  end

  def format_spec_goldens
    ConformanceCorpus.format_spec_cases.to_h do |name, options|
      view = Fontist::RubyTier.format_spec(options)
      [name, view.transform_keys(&:to_s)]
    end
  end

  def instance_coordinate_goldens
    ConformanceCorpus.instance_coordinate_cases.to_h do |instance|
      begin
        coords = Fontist::RubyTier.parse_instance_coordinates(instance)
        [instance, { "coordinates" => coords }]
      rescue StandardError => e
        [instance, { "error" => e.message }]
      end
    end
  end
  # ---- discovery and scoped policy goldens (fontist#706) ----------------- #

  def font_dirs_goldens
    ConformanceCorpus.font_dir_cases.to_h do |c|
      result = Fontist::RubyTier.font_dirs(c[:env])
      [c[:name], ConformanceCorpus.font_dirs_view(result)]
    end
  end

  def generic_family_goldens
    ConformanceCorpus.generic_family_cases.to_h do |c|
      result = Fontist::RubyTier.generic_family(
        c[:generic], c[:os],
        service: Array(c[:service]), sans_service: Array(c[:sans_service]),
        own: Array(c[:own]), faces: Array(c[:faces])
      )
      [c[:name], result]
    end
  end

  def scoped_canonical_goldens
    ConformanceCorpus.scoped_canonical_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_canonical_family(
        c[:family], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_has_family_goldens
    ConformanceCorpus.scoped_has_family_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_has_family(
        c[:family], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_has_style_goldens
    ConformanceCorpus.scoped_has_style_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_has_style(
        c[:family], c[:style], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_face_goldens
    ConformanceCorpus.scoped_face_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_face(
        c[:family], c[:style], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], ConformanceCorpus.resolution_view(result)]
    end
  end

  def scoped_exact_face_goldens
    ConformanceCorpus.scoped_exact_face_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_exact_face(
        c[:family], c[:style], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], ConformanceCorpus.located_view(result)]
    end
  end

  def scoped_traits_goldens
    ConformanceCorpus.scoped_traits_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_traits_of(
        c[:family], c[:style], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_linked_goldens
    ConformanceCorpus.scoped_linked_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_linked_style(
        c[:family], c[:current], bold: c[:bold], italic: c[:italic],
        own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_axes_goldens
    ConformanceCorpus.scoped_axes_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_axes(
        c[:family], c[:style], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result.map { |axis| ConformanceCorpus.axis_view(axis) }]
    end
  end

  def scoped_substitute_goldens
    ConformanceCorpus.scoped_substitute_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_substitute_family(
        c[:family], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], ConformanceCorpus.substitute_view(result)]
    end
  end

  def scoped_replacement_goldens
    ConformanceCorpus.scoped_replacement_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_replacement_face(
        c[:family], c[:style], c[:characters], own: Array(c[:own]),
        faces: c[:faces], coverage: c[:coverage]
      )
      [c[:name], ConformanceCorpus.located_view(result)]
    end
  end

  def scoped_fallback_goldens
    ConformanceCorpus.scoped_fallback_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_fallback(
        c[:c], exclude: c[:exclude], language: c[:language],
        prefer_sans: c[:prefer_sans], own: Array(c[:own]), faces: c[:faces],
        coverage: c[:coverage]
      )
      [c[:name], ConformanceCorpus.located_view(result)]
    end
  end

  def scoped_postscript_goldens
    ConformanceCorpus.scoped_postscript_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_postscript_face(
        c[:name_arg], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_families_goldens
    ConformanceCorpus.scoped_families_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_families(
        own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def scoped_family_infos_goldens
    ConformanceCorpus.scoped_family_infos_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_family_infos(
        own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result.map { |info| ConformanceCorpus.family_info_view(info) }]
    end
  end

  def scoped_styles_goldens
    ConformanceCorpus.scoped_styles_cases.to_h do |c|
      result = Fontist::RubyTier.scoped_styles(
        c[:family], own: Array(c[:own]), faces: c[:faces]
      )
      [c[:name], result]
    end
  end

  def metric_candidate_goldens
    ConformanceCorpus.metric_candidate_cases.to_h do |family|
      [family, Fontist::RubyTier.metric_family_candidates(family)]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  corpus = ARGV[0] || ConformanceGoldens::DEFAULT_CORPUS
  out = ARGV[1] || ConformanceGoldens::DEFAULT_OUT
  goldens = ConformanceGoldens.build(corpus)
  File.write(out, "#{JSON.pretty_generate(goldens)}\n")
  puts "Wrote #{out} (#{File.size(out)} bytes, #{goldens['formulas'].size} formulas)"
end
