# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "fileutils"
require "lutaml/model"

module Fontist
  module Foundry
    # Customer-side record of a verified foundry installation. Stored under
    # ~/.fontist/foundry/<name>.yaml. It records the pinned public key (not
    # a secret) and the environment variable name holding a repository
    # token — never the token itself.
    class TrustRecord < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :name, :string
      attribute :url, :string
      attribute :version, :string
      attribute :manifest_sha256, :string
      attribute :key_id, :string
      attribute :public_key_fingerprint, :string
      attribute :public_key_pem, :string
      attribute :token_env, :string
      attribute :token_user, :string
      attribute :formulas, :string, collection: true, default: []
      attribute :license_terms, :string, collection: true, default: []
      attribute :attribution_file, :string
      attribute :setup_at, :string
      attribute :updated_at, :string

      key_value do
        map "schema_version", to: :schema_version
        map "name", to: :name
        map "url", to: :url
        map "version", to: :version
        map "manifest_sha256", to: :manifest_sha256
        map "key_id", to: :key_id
        map "public_key_fingerprint", to: :public_key_fingerprint
        map "public_key_pem", to: :public_key_pem
        map "token_env", to: :token_env, render_nil: false
        map "token_user", to: :token_user, render_nil: false
        map "formulas", to: :formulas
        map "license_terms", to: :license_terms
        map "attribution_file", to: :attribution_file
        map "setup_at", to: :setup_at
        map "updated_at", to: :updated_at
      end

      def validate!
        unless schema_version == SCHEMA_VERSION
          raise Error, "Unsupported trust record schema version: " \
                       "#{schema_version}"
        end
        if name.to_s.empty? || url.to_s.empty? || version.to_s.empty?
          raise Error, "Trust record is missing name, url or version."
        end
        if public_key_pem.to_s.empty? || key_id.to_s.empty?
          raise Error, "Trust record is missing its pinned public key."
        end

        self
      end
    end

    class TrustStore
      DIRECTORY = "foundry".freeze
      NAME_PATTERN = /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/

      attr_reader :root

      def initialize(root = nil)
        @root = root || Fontist.fontist_path.join(DIRECTORY)
      end

      def exists?(name)
        File.file?(record_path(name))
      end

      def load(name)
        path = record_path(name)
        unless File.file?(path)
          raise Errors::RepoNotFoundError,
                "Foundry '#{name}' is not registered."
        end

        TrustRecord.from_yaml(File.read(path)).validate!
      rescue Lutaml::Model::Error => e
        raise Error, "Invalid trust record for '#{name}': #{e.message}"
      end

      def save(record)
        FileUtils.mkdir_p(@root)
        File.write(record_path(record.name), record.to_yaml)
        record
      end

      def all
        names.map { |name| load(name) }
      end

      def names
        return [] unless Dir.exist?(@root)

        Dir.glob(File.join(@root.to_s, "*.yaml")).map do |path|
          File.basename(path, ".yaml")
        end
      end

      def delete(name)
        path = record_path(name)
        File.delete(path) if File.file?(path)
      end

      def validate_name!(name)
        value = name.to_s
        unless value.match?(NAME_PATTERN) && !value.include?("..")
          raise Error, "Invalid foundry name: #{name.inspect}"
        end

        value
      end

      private

      def record_path(name)
        safe = validate_name!(name)
        File.join(@root.to_s, "#{safe}.yaml")
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
