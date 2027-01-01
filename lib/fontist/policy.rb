# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  # One allow/deny rule in a compliance policy. Condition fields accept a
  # scalar or a list; every present condition field must match, values
  # within a field match with OR semantics.
  class PolicyRule < Lutaml::Model::Serializable
    attribute :id, :string
    attribute :description, :string
    attribute :action, :string
    attribute :license_category, :string, collection: true, default: []
    attribute :spdx_license, :string, collection: true, default: []
    attribute :rfn, :string, collection: true, default: []
    attribute :embedding, :string, collection: true, default: []
    attribute :fs_type_bits, :string, collection: true, default: []
    attribute :fs_type, :string, collection: true, default: []
    attribute :source, :string, collection: true, default: []
    attribute :sources_allowlist, :string, collection: true, default: []
    attribute :formula, :string, collection: true, default: []
    attribute :font, :string, collection: true, default: []

    key_value do
      map "id", to: :id
      map "description", to: :description, render_nil: false
      map "action", to: :action
      map "license_category", to: :license_category, render_nil: false
      map "spdx_license", to: :spdx_license, render_nil: false
      map "rfn", to: :rfn, render_nil: false
      map "embedding", to: :embedding, render_nil: false
      map "fs_type_bits", to: :fs_type_bits, render_nil: false
      map "fs_type", to: :fs_type, render_nil: false
      map "source", to: :source, render_nil: false
      map "sources_allowlist", to: :sources_allowlist, render_nil: false
      map "formula", to: :formula, render_nil: false
      map "font", to: :font, render_nil: false
    end
  end

  # Compliance policy over license category, OS/2 fsType embedding bits,
  # RFN flags and formula provenance/source allowlists.
  class Policy < Lutaml::Model::Serializable
    SCHEMA_VERSION = 1
    ACTIONS = RactorSupport.deep_freeze(%w[allow deny])

    autoload :SarifReport, "#{__dir__}/policy/sarif"
    autoload :JUnitReport, "#{__dir__}/policy/junit"

    attribute :schema_version, :integer, default: SCHEMA_VERSION
    attribute :name, :string
    attribute :description, :string
    attribute :default_action, :string, default: "deny"
    attribute :rules, PolicyRule, collection: true, default: []

    key_value do
      map "schema_version", to: :schema_version, render_default: true
      map "name", to: :name, render_nil: false
      map "description", to: :description, render_nil: false
      map "default", to: :default_action, render_default: true
      map "rules", to: :rules, render_empty: true
    end

    class << self
      def from_file(path)
        content = File.read(path)
        policy =
          if content.lstrip.start_with?("{")
            from_json(content)
          else
            from_yaml(content)
          end
        policy.validate!
      rescue StandardError => e
        raise e if e.is_a?(Fontist::Errors::InvalidPolicyError)

        raise Fontist::Errors::InvalidPolicyError,
              "Policy could not be read from #{path}: #{e.message}"
      end

      def load_from_env
        path = ENV["FONTIST_POLICY"].to_s.strip
        return nil if path.empty?

        from_file(path)
      end

      def render_report(evaluation, format: "text")
        case format.to_s.strip.downcase
        when "text"
          evaluation.text_report
        when "sarif"
          report = SarifReport.from_evaluation(evaluation)
          "#{Fontist::JSON.pretty(report.to_hash)}\n"
        when "junit"
          JUnitReport.from_evaluation(evaluation).to_xml(declaration: "1.0")
        else
          raise Fontist::Errors::ComplianceError,
                "Unknown policy report format '#{format}'. " \
                "Supported: text, sarif, junit."
        end
      end
    end

    def validate!
      unless schema_version == SCHEMA_VERSION
        raise Fontist::Errors::InvalidPolicyError,
              "Unsupported policy schema version: #{schema_version}. " \
              "Supported: #{SCHEMA_VERSION}."
      end
      validate_action!(default_action, "default")
      Array(rules).each { |rule| validate_rule!(rule) }
      self
    end

    def evaluate(lockfile)
      results = []
      Array(lockfile.formulas).each do |formula|
        Array(formula.fonts).each do |font|
          Array(font.styles).each do |style|
            results << evaluate_target(build_target(formula, font, style))
          end
        end
      end
      Evaluation.new(policy: self, results: results)
    end

    def evaluate_formula(formula, font_name: nil, installed: false)
      lockfile = Lockfile.build_for_formula(
        formula, font_name: font_name, installed: installed
      )
      evaluate(lockfile)
    end

    # Enforce the policy on a formula about to be installed. Returns the
    # allowed evaluation or raises PolicyViolationError when any selected
    # style is denied.
    def authorize_license!(formula, font_name: nil, installed: false)
      evaluation = evaluate_formula(formula, font_name: font_name,
                                             installed: installed)
      if evaluation.denied?
        raise Fontist::Errors::PolicyViolationError.new(evaluation)
      end

      evaluation
    end

    private

    def validate_action!(action, context)
      return if ACTIONS.include?(action.to_s.strip.downcase)

      raise Fontist::Errors::InvalidPolicyError,
            "#{context}: action must be 'allow' or 'deny', " \
            "got #{action.inspect}."
    end

    def validate_rule!(rule)
      if rule.id.to_s.strip.empty?
        raise Fontist::Errors::InvalidPolicyError,
              "Every policy rule must declare an id."
      end
      context = "Rule '#{rule.id}'"
      validate_action!(rule.action, context)
      validate_values!(rule.license_category, context,
                       "license_category") do |value|
        value == "*" || Licenses::LICENSE_CATEGORIES.include?(value.downcase)
      end
      validate_values!(rule.rfn, context, "rfn") do |value|
        value == "*" || Licenses::RFN_VALUES.include?(value.downcase)
      end
      validate_values!(rule.embedding, context, "embedding") do |value|
        !Licenses.embedding_bit(value).nil?
      end
      validate_values!(rule.fs_type_bits, context, "fs_type_bits") do |value|
        !parse_fs_type_bit(value).nil?
      end
      validate_values!(rule.fs_type, context, "fs_type") do |value|
        !parse_exact_fs_type(value).nil?
      end
    end

    def validate_values!(value, context, field, &block)
      values(value).each do |item|
        next if yield(item)

        raise Fontist::Errors::InvalidPolicyError,
              "#{context}: invalid #{field} value #{item.inspect}."
      end
    end

    def build_target(formula, font, style)
      Target.new(
        formula_key: formula.key,
        formula_name: formula.name,
        font_name: font.name,
        style_type: style.type,
        font_file: style.font,
        license_category: formula.license_category.to_s,
        spdx_license: formula.spdx_license,
        rfn: formula.rfn.to_s,
        sources: Array(formula.sources).map(&:to_s),
        embedding: Array(style.embedding).map do |label|
          Licenses.canonical_embedding_label(label)
        end,
        fs_type: style.fs_type.to_i,
      )
    end

    def evaluate_target(target)
      matched = Array(rules).find { |rule| rule_matches?(rule, target) }
      action =
        if matched
          matched.action.to_s.downcase
        else
          default_action.to_s.downcase
        end
      EvaluationResult.new(
        target: target,
        action: action,
        rule_id: matched&.id,
        rule_description: matched&.description,
      )
    end

    def rule_matches?(rule, target)
      conditions = []
      unless values(rule.license_category).empty?
        conditions << values(rule.license_category).any? do |value|
          value == "*" || target.license_category.casecmp?(value)
        end
      end
      unless values(rule.spdx_license).empty?
        conditions << values(rule.spdx_license).any? do |pattern|
          Licenses.spdx_match?(target.spdx_license, pattern)
        end
      end
      unless values(rule.rfn).empty?
        conditions << values(rule.rfn).any? do |value|
          value == "*" || target.rfn.casecmp?(value)
        end
      end
      unless values(rule.embedding).empty?
        labels = target.embedding
        conditions << values(rule.embedding).any? do |value|
          labels.include?(Licenses.canonical_embedding_label(value))
        end
      end
      unless values(rule.fs_type_bits).empty?
        bits = values(rule.fs_type_bits).filter_map do |value|
          parse_fs_type_bit(value)
        end
        conditions << bits.any? { |bit| target.fs_type.anybits?(bit) }
      end
      unless values(rule.fs_type).empty?
        exact = values(rule.fs_type).filter_map do |value|
          parse_exact_fs_type(value)
        end
        conditions << exact.any?(target.fs_type)
      end
      unless values(rule.source).empty?
        conditions << sources_match_any?(target.sources, values(rule.source))
      end
      unless values(rule.sources_allowlist).empty?
        allowlist = values(rule.sources_allowlist)
        conditions << (!target.sources.empty? &&
          target.sources.all? { |source| wildcard_any?(source, allowlist) })
      end
      unless values(rule.formula).empty?
        conditions << (wildcard_any?(target.formula_key,
                                     values(rule.formula)) ||
          wildcard_any?(target.formula_name, values(rule.formula)))
      end
      unless values(rule.font).empty?
        conditions << wildcard_any?(target.font_name, values(rule.font))
      end
      conditions.all?
    end

    def sources_match_any?(sources, patterns)
      sources.any? { |source| wildcard_any?(source, patterns) }
    end

    def wildcard_any?(value, patterns)
      return false if value.to_s.empty?

      patterns.any? do |pattern|
        File.fnmatch?(pattern.to_s, value.to_s, File::FNM_CASEFOLD)
      end
    end

    def parse_fs_type_bit(value)
      text = value.to_s.strip
      return nil if text.empty?
      return text.to_i(16) if text.match?(/\A0x[0-9a-f]+\z/i)
      return text.to_i if text.match?(/\A\d+\z/)
      return 0 if text.casecmp?("installable") || text.casecmp?("none")

      Licenses.embedding_bit(text)
    end

    def parse_exact_fs_type(value)
      text = value.to_s.strip
      return nil if text.empty?
      return text.to_i(16) if text.match?(/\A0x[0-9a-f]+\z/i)
      return text.to_i if text.match?(/\A\d+\z/)
      return 0 if text.casecmp?("installable") || text.casecmp?("none")

      Licenses.embedding_bit(text)
    end

    def values(value)
      Array(value).map { |item| item.to_s.strip }.reject(&:empty?)
    end
  end

  class Policy
    class Target
      attr_reader :formula_key, :formula_name, :font_name, :style_type,
                  :font_file, :license_category, :spdx_license, :rfn, :sources,
                  :embedding, :fs_type

      def initialize(formula_key:, formula_name:, font_name:, style_type:,
                     font_file:, license_category:, spdx_license:, rfn:,
                     sources:, embedding:, fs_type:)
        @formula_key = formula_key
        @formula_name = formula_name
        @font_name = font_name
        @style_type = style_type
        @font_file = font_file
        @license_category = license_category
        @spdx_license = spdx_license
        @rfn = rfn
        @sources = sources
        @embedding = embedding
        @fs_type = fs_type
      end
    end
  end

  class Policy
    class EvaluationResult
      attr_reader :target, :action, :rule_id, :rule_description

      def initialize(target:, action:, rule_id: nil, rule_description: nil)
        @target = target
        @action = action
        @rule_id = rule_id
        @rule_description = rule_description
      end

      def allowed?
        action == "allow"
      end

      def denied?
        !allowed?
      end

      def fs_type_hex
        format("0x%04x", target.fs_type.to_i)
      end

      def rule_label
        rule_id.to_s.empty? ? "default" : rule_id
      end

      def message_text
        decision = denied? ? "denied" : "allowed"
        details = [
          "license_category=#{target.license_category}",
          "spdx_license=#{target.spdx_license || 'none'}",
          "rfn=#{target.rfn}",
          "fs_type=#{fs_type_hex}",
          "embedding=#{target.embedding.join(',')}",
          "sources=#{target.sources.join(',')}",
        ].join("; ")
        "#{target.formula_key}: #{target.font_name} " \
          "[#{target.style_type}] (#{target.font_file}) #{decision} " \
          "by rule '#{rule_label}': #{details}"
      end

      def report_label
        denied? ? "DENY" : "ALLOW"
      end
    end
  end

  class Policy
    class Evaluation
      attr_reader :policy, :results

      def initialize(policy:, results: [])
        @policy = policy
        @results = results
      end

      def allowed?
        results.all?(&:allowed?)
      end

      def denied?
        !allowed?
      end

      def allowed_results
        results.select(&:allowed?)
      end

      def denied_results
        results.reject(&:allowed?)
      end

      def summary_line
        if allowed?
          "Policy '#{policy_label}' passed for #{results.size} target(s)."
        else
          first = denied_results.first
          "Policy '#{policy_label}' denied #{denied_results.size} of " \
            "#{results.size} target(s); first: #{first.message_text}"
        end
      end

      def text_report
        lines = [
          "Policy: #{policy_label}",
          "Default action: #{policy.default_action}",
          "Evaluated #{results.size} target(s): #{allowed_results.size} " \
          "allowed, #{denied_results.size} denied",
          "Result: #{allowed? ? 'PASS' : 'FAIL'}",
          "",
        ]
        results.each do |result|
          lines << "#{result.report_label}  #{result.message_text}"
        end
        "#{lines.join("\n")}\n"
      end

      private

      def policy_label
        name = policy.name.to_s.strip
        name.empty? ? "fontist-policy" : name
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
