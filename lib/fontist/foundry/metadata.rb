# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Foundry
    # One licensed formula entry in the source foundry.yaml.
    class FormulaSpec < Lutaml::Model::Serializable
      attribute :key, :string
      attribute :file, :string
      attribute :license_terms, :string
      attribute :attribution, :string

      key_value do
        map "key", to: :key
        map "file", to: :file, render_nil: false
        map "license_terms", to: :license_terms, render_nil: false
        map "attribution", to: :attribution, render_nil: false
      end

      def source_formula_file
        file.to_s.empty? ? "formulas/#{key}.yml" : file
      end
    end

    # The foundry source metadata file (foundry.yaml).
    #
    #   schema_version: 1
    #   name: acme-foundry
    #   title: Acme Type Foundry
    #   version: 1.0.0
    #   license_terms: terms/foundry-license.txt
    #   formulas:
    #     - key: acme_display
    #       file: formulas/acme_display.yml
    #       license_terms: terms/acme-display-license.txt
    #       attribution: Copyright (c) 2026 Acme Type Foundry.
    class Metadata < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1
      NAME_PATTERN = /\A[a-z0-9][a-z0-9._-]*\z/
      KEY_PATTERN = /\A[a-z0-9][a-z0-9_-]*\z/

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :name, :string
      attribute :title, :string
      attribute :description, :string
      attribute :version, :string
      attribute :homepage, :string
      attribute :contact, :string
      attribute :license_terms, :string
      attribute :formulas, FormulaSpec, collection: true, default: []

      key_value do
        map "schema_version", to: :schema_version
        map "name", to: :name
        map "title", to: :title, render_nil: false
        map "description", to: :description, render_nil: false
        map "version", to: :version
        map "homepage", to: :homepage, render_nil: false
        map "contact", to: :contact, render_nil: false
        map "license_terms", to: :license_terms, render_nil: false
        map "formulas", to: :formulas
      end

      class << self
        def from_file(path)
          unless File.file?(path)
            raise Error,
                  "Foundry metadata not found: #{path}"
          end

          from_yaml(File.read(path)).validate!
        rescue Lutaml::Model::Error => e
          raise Error, "Invalid foundry metadata #{path}: #{e.message}"
        end
      end

      def validate!
        unless schema_version == SCHEMA_VERSION
          raise Error, "Unsupported foundry schema version: #{schema_version}"
        end
        unless name.to_s.match?(NAME_PATTERN)
          raise Error, "Invalid foundry name: #{name.inspect}"
        end
        if version.to_s.strip.empty?
          raise Error, "Foundry metadata has no version."
        end
        if Array(formulas).empty?
          raise Error, "Foundry metadata declares no formulas."
        end
        if license_terms && !Paths.safe_relative?(license_terms)
          raise Error, "Unsafe license_terms path: #{license_terms.inspect}"
        end

        validate_formulas!
        self
      end

      private

      def validate_formulas!
        seen = {}
        formulas.each do |spec|
          unless spec.key.to_s.match?(KEY_PATTERN)
            raise Error, "Invalid formula key: #{spec.key.inspect}"
          end
          if seen[spec.key]
            raise Error, "Duplicate formula key in foundry.yaml: #{spec.key}"
          end

          seen[spec.key] = true

          unless Paths.safe_relative?(spec.source_formula_file)
            raise Error, "Unsafe formula file path: " \
                         "#{spec.source_formula_file.inspect}"
          end
          if spec.license_terms && !Paths.safe_relative?(spec.license_terms)
            raise Error,
                  "Unsafe license_terms path: #{spec.license_terms.inspect}"
          end
        end
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
