# frozen_string_literal: true

require "spec_helper"
require "json"

RSpec.describe "Product-kernel conformance goldens" do
  goldens = JSON.parse(File.read(ConformanceCorpus::GOLDENS_PATH))
  corpus = ConformanceCorpus.formulas

  def tiers
    Fontist::Engine.available_tiers.map do |name|
      case name
      when :native then Fontist::Native
      when :ffi then Fontist::Ffi
      else Fontist::RubyTier
      end
    end
  end

  def style_names(yaml)
    formula = Fontist::Formula.from_yaml(yaml)
    formula.all_fonts.flat_map(&:styles)
      .map { |style| (style.preferred_type || style.type).to_s }
  end

  def declared_triples(weights)
    weights.entries.map { |entry| [entry.family_name, entry.style_type, entry.weight] }
  end

  it "always includes the Ruby reference tier" do
    expect(tiers).to include(Fontist::RubyTier)
  end

  it "selects the tier FONTIST_ENGINE forces" do
    forced = ENV.fetch("FONTIST_ENGINE", "")
    next unless %w[ruby native ffi].include?(forced)

    expect(Fontist::Engine.tier).to eq(forced.to_sym)
  end

  %w[canonical_for pure_weight_name].each do |surface|
    it "answers #{surface} identically on every available tier" do
      tiers.each do |tier|
        goldens.fetch(surface).each do |input, expected|
          expect(tier.public_send(surface, input)).to eq(expected),
            "#{surface}(#{input.inspect}) on #{tier}"
        end
      end
    end
  end

  it "parses declared weights identically on every available tier" do
    tiers.each do |tier|
      corpus.each do |path, yaml|
        rows = declared_triples(tier.declared_weights_from_yaml(yaml))
        expect(rows).to eq(goldens.fetch("declared_weights").fetch(path)),
          "#{path} on #{tier}"
      end
    end
  end

  it "resolves css faces identically on every available tier" do
    tiers.each do |tier|
      corpus.each do |path, yaml|
        expect(tier.css_faces(style_names(yaml)))
          .to eq(goldens.fetch("css_faces").fetch(path)), "#{path} on #{tier}"
      end
    end
  end

  it "builds the formula indexes identically on every available tier" do
    expected = goldens.fetch("indexes")
    files = corpus.to_h
    tiers.each do |tier|
      result = tier.build_indexes(files, "")
      expect(result.default_family.to_a).to eq(expected.fetch("default_family")),
        "default_family on #{tier}"
      expect(result.preferred_family.to_a).to eq(expected.fetch("preferred_family")),
        "preferred_family on #{tier}"
      expect(result.filename.to_a).to eq(expected.fetch("filename")),
        "filename on #{tier}"
      expect(result.unreadable.map(&:path))
        .to eq(expected.fetch("unreadable").map(&:first)), "unreadable on #{tier}"
    end
  end

  it "reads OS/2 weights identically on every available tier" do
    tiers.each do |tier|
      goldens.fetch("file_weight").each do |entry|
        weight = tier.file_weight(entry.fetch("path"),
                                  font_index: entry.fetch("font_index"))
        expect(weight).to eq(entry.fetch("weight")),
          "#{entry.fetch('path')}##{entry.fetch('font_index').inspect} on #{tier}"
      end
    end
  end

  it "resolves weights_for identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.weights_for_cases.each do |kase|
        cuts = tier.weights_for(kase[:family], kase[:located], kase[:declared])
        triples = cuts.map { |cut| [cut.family, cut.style, cut.path, cut.weight] }
        expect(triples).to eq(goldens.fetch("weights_for").fetch(kase[:name])),
          "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "locates manifest cuts identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.manifest_cases.each do |kase|
        cuts = tier.manifest_locate(
          kase[:family], kase[:styles], kase[:located],
          ConformanceCorpus.spec(kase[:spec])
        )
        rows = cuts.map do |cut|
          { "type" => cut.type, "full_name" => cut.full_name,
            "weight" => cut.weight, "paths" => cut.paths }
        end
        expect(rows).to eq(goldens.fetch("manifest").fetch(kase[:name])),
          "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "selects located manifest entries identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.manifest_select_cases.each do |kase|
        selected = tier.manifest_select_located(
          kase[:located], ConformanceCorpus.spec(kase[:spec])
        )
        rows = selected.map { |row| row.transform_keys(&:to_s) }
        expect(rows)
          .to eq(goldens.fetch("manifest_select_located").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "groups located manifest entries identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.manifest_select_cases.each do |kase|
        spec = ConformanceCorpus.spec(kase[:spec])
        selected = tier.manifest_select_located(kase[:located], spec)
        cuts = tier.manifest_group_paths(selected)
        rows = cuts.map do |cut|
          { "type" => cut.type, "full_name" => cut.full_name,
            "weight" => cut.weight, "paths" => cut.paths }
        end
        expect(rows)
          .to eq(goldens.fetch("manifest_group_paths").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "plans weight installs identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.plan_install_cases.each do |kase|
        plan = tier.plan_install(kase[:formula], kase[:family],
                                 kase[:requested], kase[:present])
        rows = {
          "styles" => plan.styles.map do |style|
            { "family_name" => style.family_name, "type" => style.type,
              "font" => style.font, "source_font" => style.source_font,
              "weight" => style.weight }
          end,
          "instances" => plan.instances.map do |request|
            { "family_name" => request.family_name, "type" => request.type,
              "font" => request.font,
              "source_font" => request.source_font,
              "weight" => request.weight }
          end,
          "unreachable" => plan.unreachable,
        }
        expect(rows).to eq(goldens.fetch("plan_install").fetch(kase[:name])),
          "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "normalizes FormatSpec options identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.format_spec_cases.each do |name, options|
        view = tier.format_spec(options).transform_keys(&:to_s)
        expect(view).to eq(goldens.fetch("format_spec").fetch(name)),
          "#{name} on #{tier}"
      end
    end
  end

  it "parses instance coordinates identically on every available tier" do
    tiers.each do |tier|
      goldens.fetch("instance_coordinates").each do |input, expected|
        if expected.key?("error")
          expect { tier.parse_instance_coordinates(input) }
            .to raise_error(Fontist::Errors::InstanceError, expected["error"]),
              "#{input.inspect} on #{tier}"
        else
          expect(tier.parse_instance_coordinates(input))
            .to eq(expected.fetch("coordinates")), "#{input.inspect} on #{tier}"
        end
      end
    end
  end

  it "discovers the same font directories on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.font_dir_cases.each do |kase|
        result = ConformanceCorpus.font_dirs_view(tier.font_dirs(kase[:env]))
        expect(result).to eq(goldens.fetch("font_dirs").fetch(kase[:name])),
          "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "resolves generic families identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.generic_family_cases.each do |kase|
        result = tier.generic_family(
          kase[:generic], kase[:os],
          service: Array(kase[:service]),
          sans_service: Array(kase[:sans_service]),
          own: Array(kase[:own]), faces: kase[:faces]
        )
        expect(result).to eq(goldens.fetch("generic_family").fetch(kase[:name])),
          "#{kase[:name]} on #{tier}"
      end
    end
  end

  {
    "scoped_canonical_family" => :scoped_canonical_cases,
    "scoped_has_family" => :scoped_has_family_cases,
    "scoped_has_style" => :scoped_has_style_cases,
    "scoped_exact_face" => :scoped_exact_face_cases,
    "scoped_traits_of" => :scoped_traits_cases,
    "scoped_linked_style" => :scoped_linked_cases,
    "scoped_axes" => :scoped_axes_cases,
    "scoped_substitute_family" => :scoped_substitute_cases,
    "scoped_postscript_face" => :scoped_postscript_cases,
  }.each do |surface, cases_method|
    it "answers #{surface} identically on every available tier" do
      tiers.each do |tier|
        ConformanceCorpus.public_send(cases_method).each do |kase|
          actual = send("scoped_case_#{surface}", tier, kase)
          expect(actual).to eq(goldens.fetch(surface).fetch(kase[:name])),
            "#{kase[:name]} on #{tier}"
        end
      end
    end
  end

  def scoped_case_scoped_canonical_family(tier, kase)
    tier.scoped_canonical_family(kase[:family], own: Array(kase[:own]),
                                                    faces: kase[:faces])
  end

  def scoped_case_scoped_has_family(tier, kase)
    tier.scoped_has_family(kase[:family], own: Array(kase[:own]),
                                            faces: kase[:faces])
  end

  def scoped_case_scoped_has_style(tier, kase)
    tier.scoped_has_style(kase[:family], kase[:style],
                          own: Array(kase[:own]), faces: kase[:faces])
  end

  def scoped_case_scoped_exact_face(tier, kase)
    ConformanceCorpus.located_view(
      tier.scoped_exact_face(kase[:family], kase[:style],
                             own: Array(kase[:own]), faces: kase[:faces]),
    )
  end

  def scoped_case_scoped_traits_of(tier, kase)
    tier.scoped_traits_of(kase[:family], kase[:style],
                          own: Array(kase[:own]), faces: kase[:faces])
  end

  def scoped_case_scoped_linked_style(tier, kase)
    tier.scoped_linked_style(kase[:family], kase[:current],
                             bold: kase[:bold], italic: kase[:italic],
                             own: Array(kase[:own]), faces: kase[:faces])
  end

  def scoped_case_scoped_axes(tier, kase)
    tier.scoped_axes(kase[:family], kase[:style],
                     own: Array(kase[:own]), faces: kase[:faces])
      .map { |axis| ConformanceCorpus.axis_view(axis) }
  end

  def scoped_case_scoped_substitute_family(tier, kase)
    ConformanceCorpus.substitute_view(
      tier.scoped_substitute_family(kase[:family],
                                    own: Array(kase[:own]),
                                    faces: kase[:faces]),
    )
  end

  def scoped_case_scoped_postscript_face(tier, kase)
    tier.scoped_postscript_face(kase[:name_arg], own: Array(kase[:own]),
                                                  faces: kase[:faces])
  end

  it "resolves scoped faces identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.scoped_face_cases.each do |kase|
        result = tier.scoped_face(kase[:family], kase[:style],
                                  own: Array(kase[:own]), faces: kase[:faces])
        expect(ConformanceCorpus.resolution_view(result))
          .to eq(goldens.fetch("scoped_face").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "scores replacement faces identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.scoped_replacement_cases.each do |kase|
        result = tier.scoped_replacement_face(
          kase[:family], kase[:style], kase[:characters],
          own: Array(kase[:own]), faces: kase[:faces],
          coverage: kase[:coverage]
        )
        expect(ConformanceCorpus.located_view(result))
          .to eq(goldens.fetch("scoped_replacement_face").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "answers fallback lookups identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.scoped_fallback_cases.each do |kase|
        result = tier.scoped_fallback(
          kase[:c], exclude: kase[:exclude], language: kase[:language],
          prefer_sans: kase[:prefer_sans], own: Array(kase[:own]),
          faces: kase[:faces], coverage: kase[:coverage]
        )
        expect(ConformanceCorpus.located_view(result))
          .to eq(goldens.fetch("scoped_fallback").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "lists families, styles and family infos identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.scoped_families_cases.each do |kase|
        expect(tier.scoped_families(own: Array(kase[:own]), faces: kase[:faces]))
          .to eq(goldens.fetch("scoped_families").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
      ConformanceCorpus.scoped_family_infos_cases.each do |kase|
        infos = tier.scoped_family_infos(own: Array(kase[:own]),
                                         faces: kase[:faces])
          .map { |info| ConformanceCorpus.family_info_view(info) }
        expect(infos)
          .to eq(goldens.fetch("scoped_family_infos").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
      ConformanceCorpus.scoped_styles_cases.each do |kase|
        expect(tier.scoped_styles(kase[:family], own: Array(kase[:own]),
                                                  faces: kase[:faces]))
          .to eq(goldens.fetch("scoped_styles").fetch(kase[:name])),
                "#{kase[:name]} on #{tier}"
      end
    end
  end

  it "lists metric-compatible candidates identically on every available tier" do
    tiers.each do |tier|
      ConformanceCorpus.metric_candidate_cases.each do |family|
        expect(tier.metric_family_candidates(family))
          .to eq(goldens.fetch("metric_family_candidates").fetch(family)),
                "#{family} on #{tier}"
      end
    end
  end
end
