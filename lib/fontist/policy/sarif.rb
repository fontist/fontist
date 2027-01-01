# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  class Policy
    # SARIF 2.1.0 report models for policy check results.
    class SarifReport < Lutaml::Model::Serializable
      SCHEMA_URI = "https://docs.oasis-open.org/sarif/sarif/v2.1.0/cs01/" \
                   "schemas/sarif-schema-2.1.0.json".freeze

      class Message < Lutaml::Model::Serializable
        attribute :text, :string

        key_value do
          map "text", to: :text
        end
      end

      class RuleProperties < Lutaml::Model::Serializable
        attribute :action, :string

        key_value do
          map "action", to: :action
        end
      end

      class Rule < Lutaml::Model::Serializable
        attribute :id, :string
        attribute :name, :string
        attribute :short_description, Message
        attribute :properties, RuleProperties

        key_value do
          map "id", to: :id
          map "name", to: :name
          map "shortDescription", to: :short_description
          map "properties", to: :properties, render_nil: false
        end
      end

      class Driver < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :version, :string
        attribute :information_uri, :string
        attribute :rules, Rule, collection: true, default: []

        key_value do
          map "name", to: :name
          map "version", to: :version
          map "informationUri", to: :information_uri
          map "rules", to: :rules, render_empty: true
        end
      end

      class Tool < Lutaml::Model::Serializable
        attribute :driver, Driver

        key_value do
          map "driver", to: :driver
        end
      end

      class ArtifactLocation < Lutaml::Model::Serializable
        attribute :uri, :string

        key_value do
          map "uri", to: :uri
        end
      end

      class PhysicalLocation < Lutaml::Model::Serializable
        attribute :artifact_location, ArtifactLocation

        key_value do
          map "artifactLocation", to: :artifact_location
        end
      end

      class Location < Lutaml::Model::Serializable
        attribute :physical_location, PhysicalLocation

        key_value do
          map "physicalLocation", to: :physical_location
        end
      end

      class ResultTarget < Lutaml::Model::Serializable
        attribute :formula, :string
        attribute :formula_name, :string
        attribute :font, :string
        attribute :style, :string
        attribute :file, :string
        attribute :license_category, :string
        attribute :spdx_license, :string
        attribute :rfn, :string
        attribute :fs_type, :string
        attribute :embedding, :string
        attribute :sources, :string
        attribute :rule, :string
        attribute :action, :string

        key_value do
          map "formula", to: :formula
          map "formula_name", to: :formula_name, render_nil: false
          map "font", to: :font
          map "style", to: :style
          map "file", to: :file
          map "license_category", to: :license_category
          map "spdx_license", to: :spdx_license, render_nil: false
          map "rfn", to: :rfn
          map "fs_type", to: :fs_type
          map "embedding", to: :embedding, render_empty: true
          map "sources", to: :sources, render_empty: true
          map "rule", to: :rule
          map "action", to: :action
        end
      end

      class ResultProperties < Lutaml::Model::Serializable
        attribute :fontist, ResultTarget

        key_value do
          map "fontist", to: :fontist
        end
      end

      class Result < Lutaml::Model::Serializable
        attribute :rule_id, :string
        attribute :level, :string
        attribute :message, Message
        attribute :locations, Location, collection: true, default: []
        attribute :properties, ResultProperties

        key_value do
          map "ruleId", to: :rule_id
          map "level", to: :level
          map "message", to: :message
          map "locations", to: :locations
          map "properties", to: :properties
        end
      end

      class Summary < Lutaml::Model::Serializable
        attribute :policy, :string
        attribute :evaluated, :integer
        attribute :allowed, :integer
        attribute :denied, :integer

        key_value do
          map "policy", to: :policy
          map "evaluated", to: :evaluated
          map "allowed", to: :allowed
          map "denied", to: :denied
        end
      end

      class RunProperties < Lutaml::Model::Serializable
        attribute :fontist, Summary

        key_value do
          map "fontist", to: :fontist
        end
      end

      class Run < Lutaml::Model::Serializable
        attribute :tool, Tool
        attribute :results, Result, collection: true, default: []
        attribute :properties, RunProperties

        key_value do
          map "tool", to: :tool
          map "results", to: :results, render_empty: true
          map "properties", to: :properties
        end
      end

      attribute :schema, :string
      attribute :version, :string
      attribute :runs, Run, collection: true, default: []

      key_value do
        map "$schema", to: :schema
        map "version", to: :version
        map "runs", to: :runs, render_empty: true
      end

      class << self
        def from_evaluation(evaluation)
          denied = evaluation.denied_results
          new(
            schema: SCHEMA_URI,
            version: "2.1.0",
            runs: [
              Run.new(
                tool: Tool.new(
                  driver: Driver.new(
                    name: "fontist",
                    version: Fontist::VERSION,
                    information_uri: "https://github.com/fontist/fontist",
                    rules: rule_descriptors(evaluation, denied),
                  ),
                ),
                results: denied.map { |result| sarif_result(result) },
                properties: RunProperties.new(
                  fontist: Summary.new(
                    policy: evaluation.policy.name.to_s,
                    evaluated: evaluation.results.size,
                    allowed: evaluation.allowed_results.size,
                    denied: denied.size,
                  ),
                ),
              ),
            ],
          )
        end

        private

        def rule_descriptors(evaluation, denied)
          keys = denied.map { |result| result.rule_id.to_s }.uniq.sort
          keys.map do |rule_id|
            rule = evaluation.policy.rules.find { |r| r.id.to_s == rule_id }
            describe_rule(evaluation, rule_id, rule)
          end
        end

        def describe_rule(evaluation, rule_id, rule)
          default = rule_id.empty?
          id = default ? "fontist-policy/default" : "fontist-policy/#{rule_id}"
          description = rule&.description.to_s.strip
          description = "Policy rule '#{id}'" if description.empty?
          action =
            if rule
              rule.action.to_s.downcase
            else
              evaluation.policy.default_action.to_s.downcase
            end
          Rule.new(
            id: id,
            name: default ? "default" : rule_id,
            short_description: Message.new(text: description),
            properties: RuleProperties.new(action: action),
          )
        end

        def sarif_result(result)
          target = result.target
          Result.new(
            rule_id: "fontist-policy/#{result.rule_label}",
            level: "error",
            message: Message.new(text: result.message_text),
            locations: [
              Location.new(
                physical_location: PhysicalLocation.new(
                  artifact_location: ArtifactLocation.new(
                    uri: target.font_file,
                  ),
                ),
              ),
            ],
            properties: ResultProperties.new(
              fontist: ResultTarget.new(
                formula: target.formula_key,
                formula_name: target.formula_name,
                font: target.font_name,
                style: target.style_type,
                file: target.font_file,
                license_category: target.license_category,
                spdx_license: target.spdx_license,
                rfn: target.rfn,
                fs_type: result.fs_type_hex,
                embedding: target.embedding.join(","),
                sources: target.sources.join(","),
                rule: result.rule_label,
                action: result.action,
              ),
            ),
          )
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
