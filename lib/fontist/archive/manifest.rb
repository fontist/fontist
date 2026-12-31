require "lutaml/model"
require "omnizip"

module Fontist
  module Archive
    class FileEntry < Lutaml::Model::Serializable
      attribute :path, :string
      attribute :sha256, :string
      attribute :size, :integer

      key_value do
        map "path", to: :path
        map "sha256", to: :sha256
        map "size", to: :size
      end
    end

    class FormulaEntry < Lutaml::Model::Serializable
      attribute :key, :string
      attribute :name, :string
      attribute :version, :string
      attribute :license_url, :string
      attribute :files, FileEntry, collection: true, default: []

      key_value do
        map "key", to: :key
        map "name", to: :name
        map "version", to: :version
        map "license_url", to: :license_url
        map "files", to: :files
      end
    end

    class Manifest < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1
      MANIFEST_NAME = "manifest.yml".freeze

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :created_at, :string
      attribute :fonts, :string, collection: true, default: []
      attribute :formulas, FormulaEntry, collection: true, default: []

      key_value do
        map "schema_version", to: :schema_version
        map "created_at", to: :created_at
        map "fonts", to: :fonts
        map "formulas", to: :formulas
      end

      class << self
        def build(fonts: [], formulas: [], created_at: Time.now.utc.iso8601)
          new(schema_version: SCHEMA_VERSION, created_at: created_at,
              fonts: fonts, formulas: formulas)
        end

        # Read and validate the manifest from an archive.
        def read(archive_path)
          path = archive_path.to_s
          raise Error, "Archive not found: #{path}" unless File.exist?(path)

          manifest = nil
          Omnizip::Archive.open(path) do |archive|
            names = archive.entries.map(&:name)
            unless names.include?(MANIFEST_NAME)
              raise Error, "Archive has no #{MANIFEST_NAME}."
            end

            manifest = from_yaml(archive.read(MANIFEST_NAME))
          end
          manifest.validate!
        end
      end

      def validate!
        unless schema_version == SCHEMA_VERSION
          raise Error,
                "Unsupported archive schema version: #{schema_version}."
        end

        formulas.each do |formula|
          validate_formula!(formula)
        end
        self
      end

      # Relative path of a file inside the fonts directory (without the
      # leading "fonts/" segment), or nil when the entry escapes its
      # formula's directory.
      def self.file_target(formula, file)
        prefix = "fonts/#{formula.key}/"
        path = file.path.to_s
        return nil unless path.start_with?(prefix)

        rest = path.delete_prefix(prefix)
        parts = rest.split("/")
        return nil if rest.empty? ||
          parts.any? { |part| part.empty? || part == "." || part == ".." }

        rest
      end

      private

      def validate_formula!(formula)
        if formula.key.to_s.strip.empty?
          raise Error, "Archive manifest has a formula entry without a key."
        end
        if formula.key.include?("..") || formula.key.start_with?("/")
          raise Error, "Unsafe formula key in archive: #{formula.key}"
        end

        formula.files.each do |file|
          next if self.class.file_target(formula, file)

          raise Error, "Unsafe archive entry path: #{file.path}"
        end
      end
    end
  end
end
