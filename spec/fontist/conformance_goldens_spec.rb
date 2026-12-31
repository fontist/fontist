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
end
