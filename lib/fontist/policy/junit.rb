# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  class Policy
    # JUnit XML report models for policy check results.
    class JUnitReport < Lutaml::Model::Serializable
      class Failure < Lutaml::Model::Serializable
        attribute :message, :string
        attribute :type, :string
        attribute :body, :string

        xml do
          root "failure"
          map_attribute "message", to: :message
          map_attribute "type", to: :type
          map_content to: :body
        end
      end

      class TestCase < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :classname, :string
        attribute :time, :string
        attribute :failure, Failure

        xml do
          root "testcase"
          map_attribute "name", to: :name
          map_attribute "classname", to: :classname
          map_attribute "time", to: :time
          map_element "failure", to: :failure, render_nil: false
        end
      end

      class TestSuite < Lutaml::Model::Serializable
        attribute :name, :string
        attribute :tests, :integer
        attribute :failures, :integer
        attribute :errors, :integer
        attribute :time, :string
        attribute :cases, TestCase, collection: true, default: []

        xml do
          root "testsuite"
          map_attribute "name", to: :name
          map_attribute "tests", to: :tests
          map_attribute "failures", to: :failures
          map_attribute "errors", to: :errors
          map_attribute "time", to: :time
          map_element "testcase", to: :cases
        end
      end

      attribute :name, :string
      attribute :tests, :integer
      attribute :failures, :integer
      attribute :errors, :integer
      attribute :time, :string
      attribute :suites, TestSuite, collection: true, default: []

      xml do
        root "testsuites"
        map_attribute "name", to: :name
        map_attribute "tests", to: :tests
        map_attribute "failures", to: :failures
        map_attribute "errors", to: :errors
        map_attribute "time", to: :time
        map_element "testsuite", to: :suites
      end

      class << self
        def from_evaluation(evaluation)
          suite_name = evaluation.policy.name.to_s.strip
          suite_name = "fontist-policy" if suite_name.empty?
          cases = evaluation.results.map do |result|
            test_case(result)
          end
          failures = evaluation.denied_results.size
          new(
            name: suite_name,
            tests: cases.size,
            failures: failures,
            errors: 0,
            time: "0",
            suites: [
              TestSuite.new(
                name: suite_name,
                tests: cases.size,
                failures: failures,
                errors: 0,
                time: "0",
                cases: cases,
              ),
            ],
          )
        end

        private

        def test_case(result)
          target = result.target
          failure = nil
          if result.denied?
            failure = Failure.new(
              message: "Denied by rule '#{result.rule_label}'",
              type: "PolicyViolation",
              body: result.message_text,
            )
          end
          TestCase.new(
            name: "#{target.formula_key}:#{target.font_name}:" \
                  "#{target.style_type}:#{target.font_file}",
            classname: "fontist.policy",
            time: "0",
            failure: failure,
          )
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
