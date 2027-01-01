# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "lutaml/model"
require "time"

module Fontist
  module Foundry
    class AuditFile < Lutaml::Model::Serializable
      attribute :path, :string
      attribute :sha256, :string
      attribute :size, :integer
      attribute :role, :string
      attribute :verified, :boolean

      key_value do
        map "path", to: :path
        map "sha256", to: :sha256
        map "size", to: :size
        map "role", to: :role
        map "verified", to: :verified
      end
    end

    class AuditFormula < Lutaml::Model::Serializable
      attribute :key, :string
      attribute :name, :string
      attribute :version, :string
      attribute :license_type, :string
      attribute :license_label, :string
      attribute :spdx_license, :string
      attribute :license_url, :string
      attribute :copyright, :string
      attribute :attribution, :string
      attribute :formula_path, :string
      attribute :formula_sha256, :string
      attribute :formula_verified, :boolean
      attribute :license_terms_path, :string
      attribute :license_terms_delivered, :boolean
      attribute :installed, :boolean
      attribute :installed_files, :string, collection: true, default: []

      key_value do
        map "key", to: :key
        map "name", to: :name
        map "version", to: :version, render_nil: false
        map "license_type", to: :license_type
        map "license_label", to: :license_label
        map "spdx_license", to: :spdx_license, render_nil: false
        map "license_url", to: :license_url, render_nil: false
        map "copyright", to: :copyright, render_nil: false
        map "attribution", to: :attribution, render_nil: false
        map "formula_path", to: :formula_path
        map "formula_sha256", to: :formula_sha256
        map "formula_verified", to: :formula_verified
        map "license_terms_path", to: :license_terms_path, render_nil: false
        map "license_terms_delivered", to: :license_terms_delivered
        map "installed", to: :installed
        map "installed_files", to: :installed_files
      end
    end

    class AuditFoundry < Lutaml::Model::Serializable
      attribute :name, :string
      attribute :url, :string
      attribute :version, :string
      attribute :repository_path, :string
      attribute :manifest_path, :string
      attribute :manifest_sha256, :string
      attribute :manifest_matches_trust, :boolean
      attribute :key_id, :string
      attribute :public_key_fingerprint, :string
      attribute :signature_verified, :boolean
      attribute :checksums_verified, :boolean
      attribute :verified, :boolean
      attribute :attribution_file, :string
      attribute :attribution_markdown_path, :string
      attribute :license_terms_dir, :string
      attribute :errors, :string, collection: true, default: []
      attribute :formulas, AuditFormula, collection: true, default: []
      attribute :files, AuditFile, collection: true, default: []

      key_value do
        map "name", to: :name
        map "url", to: :url
        map "version", to: :version
        map "repository_path", to: :repository_path
        map "manifest_path", to: :manifest_path
        map "manifest_sha256", to: :manifest_sha256, render_nil: false
        map "manifest_matches_trust", to: :manifest_matches_trust
        map "key_id", to: :key_id
        map "public_key_fingerprint", to: :public_key_fingerprint
        map "signature_verified", to: :signature_verified
        map "checksums_verified", to: :checksums_verified
        map "verified", to: :verified
        map "attribution_file", to: :attribution_file
        map "attribution_markdown_path", to: :attribution_markdown_path
        map "license_terms_dir", to: :license_terms_dir
        map "errors", to: :errors
        map "formulas", to: :formulas
        map "files", to: :files
      end

      def verified?
        !!verified
      end
    end

    # Customer-facing audit report for registered foundries: signature and
    # checksum verification, delivered license terms and attribution, and
    # the installed files per formula.
    class AuditReport < Lutaml::Model::Serializable
      SCHEMA_VERSION = 1

      attribute :schema_version, :integer, default: SCHEMA_VERSION
      attribute :generated_at, :string
      attribute :fontist_version, :string
      attribute :verified, :boolean
      attribute :foundries, AuditFoundry, collection: true, default: []

      key_value do
        map "schema_version", to: :schema_version
        map "generated_at", to: :generated_at
        map "fontist_version", to: :fontist_version
        map "verified", to: :verified
        map "foundries", to: :foundries
      end

      def verified?
        !!verified
      end
    end

    class Auditor
      def initialize(trust_store = TrustStore.new)
        @trust_store = trust_store
      end

      def call(name = nil)
        records = name ? [@trust_store.load(name)] : @trust_store.all
        foundries = records.map { |record| audit_foundry(record) }
        AuditReport.new(
          schema_version: AuditReport::SCHEMA_VERSION,
          generated_at: Time.now.utc.iso8601,
          fontist_version: Fontist::VERSION,
          verified: foundries.all?(&:verified),
          foundries: foundries,
        )
      end

      private

      def audit_foundry(record)
        dir = Foundry.repo_path(record.name).to_s
        manifest_path = File.join(dir, Manifest::MANIFEST_NAME)
        errors = []
        result = verify_package(dir, record.public_key_pem, errors)
        manifest = result&.manifest
        manifest_sha = if File.file?(manifest_path)
                         ::Digest::SHA256.file(manifest_path).hexdigest
                       end
        if manifest_sha && record.manifest_sha256 &&
            manifest_sha != record.manifest_sha256
          errors << "Manifest changed since setup; run " \
                    "`fontist foundry update #{record.name}`."
        end
        errors.concat(result.errors) if result
        build_foundry_audit(record, dir, manifest_path, manifest_sha, manifest,
                            result, errors)
      end

      def verify_package(dir, public_key_pem, errors)
        unless File.directory?(dir)
          errors << "Foundry package directory not found: #{dir}"
          return nil
        end

        Verifier.new(dir, public_key: public_key_pem).call
      rescue StandardError => e
        errors << e.message
        nil
      end

      def build_foundry_audit(record, dir, manifest_path, manifest_sha,
                              manifest, result, errors)
        formulas = manifest ? audit_formulas(record, dir, manifest, result) : []
        files = manifest ? audit_files(manifest, result) : []
        attribution_file = if manifest
                             manifest.attribution_file
                           else
                             record.attribution_file
                           end
        AuditFoundry.new(
          name: record.name,
          url: record.url,
          version: manifest ? manifest.version : record.version,
          repository_path: dir,
          manifest_path: manifest_path,
          manifest_sha256: manifest_sha,
          manifest_matches_trust: !manifest_sha.nil? &&
            manifest_sha == record.manifest_sha256,
          key_id: manifest ? manifest.key_id : record.key_id,
          public_key_fingerprint: record.public_key_fingerprint,
          signature_verified: result ? result.signature_verified : false,
          checksums_verified: result ? result.checksums_verified : false,
          verified: errors.empty? && result&.success? == true,
          attribution_file: attribution_file,
          attribution_markdown_path: File.join(dir, Manifest::ATTRIBUTION_NAME),
          license_terms_dir: File.join(dir, "licenses"),
          errors: errors,
          formulas: formulas,
          files: files,
        )
      end

      def audit_formulas(_record, dir, manifest, result)
        manifest.formulas.map do |formula|
          installed_key = installed_key(dir, formula)
          installed_files = installed_files(installed_key)
          terms_path = formula.license_terms_path.to_s
          delivered = terms_path.empty? ||
            (result.file_status[terms_path] == true)
          AuditFormula.new(
            key: formula.key,
            name: formula.name,
            version: formula.version,
            license_type: formula.license_type,
            license_label: formula.license_label,
            spdx_license: formula.spdx_license,
            license_url: formula.license_url,
            copyright: formula.copyright,
            attribution: formula.attribution,
            formula_path: File.join(dir, formula.file),
            formula_sha256: formula.sha256,
            formula_verified: result.file_status[formula.file] == true,
            license_terms_path: formula.license_terms_path,
            license_terms_delivered: delivered,
            installed: !installed_files.empty?,
            installed_files: installed_files,
          )
        end
      end

      def audit_files(manifest, result)
        manifest.files.map do |entry|
          AuditFile.new(
            path: entry.path,
            sha256: entry.sha256,
            size: entry.size,
            role: entry.role,
            verified: result.file_status[entry.path] == true,
          )
        end
      end

      def installed_key(dir, formula)
        root = Pathname.new(Fontist.formulas_path.to_s)
        relative = Pathname.new(dir).relative_path_from(root).to_s
        key = File.join(relative, formula.file.delete_suffix(".yml"))
        key.tr("\\", "/")
      rescue ArgumentError
        nil
      end

      def installed_files(installed_key)
        return [] if installed_key.nil?

        base = Fontist.fonts_path.join(installed_key)
        return [] unless Dir.exist?(base)

        Dir.glob(File.join(base.to_s, "**", "*"))
          .select { |path| File.file?(path) }.sort
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
