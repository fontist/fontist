# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "lutaml/model"

module Fontist
  module Foundry
    # One checked file in a foundry package.
    class FileEntry < Lutaml::Model::Serializable
      ROLES = %w[formula license_terms attribution].freeze

      attribute :path, :string
      attribute :sha256, :string
      attribute :size, :integer
      attribute :role, :string

      key_value do
        map "path", to: :path
        map "sha256", to: :sha256
        map "size", to: :size
        map "role", to: :role
      end
    end

    # License and font metadata for one packaged formula.
    class ManifestFormula < Lutaml::Model::Serializable
      attribute :key, :string
      attribute :name, :string
      attribute :version, :string
      attribute :file, :string
      attribute :sha256, :string
      attribute :license_type, :string
      attribute :license_label, :string
      attribute :open_license, :string
      attribute :requires_license_agreement, :string
      attribute :spdx_license, :string
      attribute :license_url, :string
      attribute :copyright, :string
      attribute :homepage, :string
      attribute :fonts, :string, collection: true, default: []
      attribute :license_terms_path, :string
      attribute :license_terms_sha256, :string
      attribute :attribution, :string

      key_value do
        map "key", to: :key
        map "name", to: :name
        map "version", to: :version, render_nil: false
        map "file", to: :file
        map "sha256", to: :sha256
        map "license_type", to: :license_type
        map "license_label", to: :license_label
        map "open_license", to: :open_license, render_nil: false
        map "requires_license_agreement", to: :requires_license_agreement,
                                          render_nil: false
        map "spdx_license", to: :spdx_license, render_nil: false
        map "license_url", to: :license_url, render_nil: false
        map "copyright", to: :copyright, render_nil: false
        map "homepage", to: :homepage, render_nil: false
        map "fonts", to: :fonts
        map "license_terms_path", to: :license_terms_path, render_nil: false
        map "license_terms_sha256", to: :license_terms_sha256,
                                    render_nil: false
        map "attribution", to: :attribution, render_nil: false
      end

      def proprietary?
        license_type.to_s == "proprietary"
      end
    end

    # The signed manifest.yaml of a foundry package. Every package file is
    # recorded with its SHA-256 and role; the manifest bytes are signed by
    # the foundry key (manifest.yaml.sig).
    class Manifest < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1
      MANIFEST_NAME = "manifest.yaml".freeze
      SIGNATURE_NAME = "manifest.yaml.sig".freeze
      CHECKSUMS_NAME = "SHA256SUMS".freeze
      ATTRIBUTION_NAME = "ATTRIBUTION.md".freeze
      ATTRIBUTION_DATA_NAME = "attribution.yaml".freeze

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :name, :string
      attribute :title, :string
      attribute :description, :string
      attribute :version, :string
      attribute :homepage, :string
      attribute :contact, :string
      attribute :created_at, :string
      attribute :key_id, :string
      attribute :signature_algorithm, :string
      attribute :attribution_file, :string
      attribute :attribution_data_file, :string
      attribute :formulas, ManifestFormula, collection: true, default: []
      attribute :files, FileEntry, collection: true, default: []

      key_value do
        map "schema_version", to: :schema_version
        map "name", to: :name
        map "title", to: :title, render_nil: false
        map "description", to: :description, render_nil: false
        map "version", to: :version
        map "homepage", to: :homepage, render_nil: false
        map "contact", to: :contact, render_nil: false
        map "created_at", to: :created_at
        map "key_id", to: :key_id
        map "signature_algorithm", to: :signature_algorithm
        map "attribution_file", to: :attribution_file
        map "attribution_data_file", to: :attribution_data_file
        map "formulas", to: :formulas
        map "files", to: :files
      end

      class << self
        def read(package_dir)
          path = File.join(package_dir.to_s, MANIFEST_NAME)
          unless File.file?(path)
            raise Error,
                  "Foundry package has no #{MANIFEST_NAME}: #{package_dir}"
          end

          from_yaml(File.read(path)).validate!
        rescue Lutaml::Model::Error => e
          raise Error, "Invalid foundry manifest #{path}: #{e.message}"
        end
      end

      def file_paths
        Array(files).map(&:path)
      end

      def find_file(path)
        Array(files).find { |entry| entry.path == path }
      end

      def formula_keys
        Array(formulas).map(&:key)
      end

      def validate!
        unless schema_version == SCHEMA_VERSION
          raise Error, "Unsupported foundry manifest schema version: " \
                       "#{schema_version}"
        end
        if name.to_s.strip.empty? || version.to_s.strip.empty?
          raise Error, "Foundry manifest is missing its name or version."
        end
        if key_id.to_s.strip.empty? || signature_algorithm.to_s.strip.empty?
          raise Error, "Foundry manifest is missing its signing key metadata."
        end
        if created_at.to_s.strip.empty?
          raise Error, "Foundry manifest is missing created_at."
        end

        validate_files!
        validate_formulas!
        validate_attribution!
        self
      end

      private

      def validate_files!
        seen = {}
        Array(files).each do |entry|
          path = entry.path.to_s
          unless Paths.safe_relative?(path)
            raise Error, "Unsafe package file path: #{path.inspect}"
          end
          if seen[path]
            raise Error, "Duplicate package file entry: #{path}"
          end

          seen[path] = true

          unless entry.sha256.to_s.match?(/\A[0-9a-f]{64}\z/)
            raise Error, "Invalid sha256 for package file #{path}"
          end
          unless FileEntry::ROLES.include?(entry.role.to_s)
            raise Error, "Unknown package file role for #{path}: " \
                         "#{entry.role.inspect}"
          end
        end
      end

      def validate_formulas!
        if Array(formulas).empty?
          raise Error, "Foundry manifest declares no formulas."
        end

        seen = {}
        Array(formulas).each do |formula|
          key = formula.key.to_s
          if seen[key]
            raise Error, "Duplicate formula entry in manifest: #{key}"
          end

          seen[key] = true
          unless Paths.safe_relative?(formula.file.to_s)
            raise Error, "Unsafe formula path: #{formula.file.inspect}"
          end
          unless formula.file == "formulas/#{key}.yml"
            raise Error,
                  "Formula file path does not match its key: #{formula.file}"
          end

          entry = find_file(formula.file)
          unless entry && entry.role == "formula" &&
              entry.sha256 == formula.sha256
            raise Error, "Formula file checksum is not recorded for #{key}"
          end

          validate_license_terms!(formula)
        end
      end

      def validate_license_terms!(formula)
        if formula.license_terms_path.to_s.empty?
          if formula.proprietary?
            raise Error, "Proprietary formula #{formula.key} has no " \
                         "license terms file."
          end
          return
        end

        path = formula.license_terms_path.to_s
        unless Paths.safe_relative?(path) && path.start_with?("licenses/")
          raise Error, "Unsafe license terms path: #{path.inspect}"
        end

        entry = find_file(path)
        unless entry && entry.role == "license_terms" &&
            entry.sha256 == formula.license_terms_sha256
          raise Error, "License terms checksum is not recorded for " \
                       "#{formula.key}"
        end
      end

      def validate_attribution!
        [attribution_file, attribution_data_file].each do |path|
          next if path.to_s.empty?

          entry = find_file(path)
          unless entry && entry.role == "attribution"
            raise Error, "Attribution file is not recorded: #{path}"
          end
        end
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
