# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "tmpdir"
require "time"

module Fontist
  module Foundry
    # Customer-side installation and update of a verified foundry package
    # from a private repository.
    class Installer
      def initialize(trust_store: TrustStore.new)
        @trust_store = trust_store
      end

      def setup(name, url, public_key:, token_env: nil,
                token_user: "x-access-token")
        Fontist::RactorSupport.assert_main_ractor!("Fontist foundry setup")
        safe_name = @trust_store.validate_name!(name)
        if @trust_store.exists?(safe_name) || Dir.exist?(repo_path(safe_name))
          raise Error, "Foundry '#{safe_name}' is already set up; run " \
                       "`fontist foundry update #{safe_name}`."
        end

        key = Signer.resolve_public_key(public_key)
        token, env_name = Git.resolve_token(token_env)
        user = token_user_for(token_user)
        Dir.mktmpdir("fontist-foundry-setup") do |tmp|
          checkout = File.join(tmp, "package")
          Git.clone(url, checkout, token: token, token_user: user)
          result = Verifier.new(checkout, public_key: key).call.verify!
          manifest = result.manifest
          manifest_bytes = File.binread(
            File.join(checkout, Manifest::MANIFEST_NAME),
          )
          register!(safe_name, checkout)
          now = Time.now.utc.iso8601
          record = TrustRecord.new(
            schema_version: TrustRecord::SCHEMA_VERSION,
            name: safe_name,
            url: url.to_s,
            version: manifest.version,
            manifest_sha256: ::Digest::SHA256.hexdigest(manifest_bytes),
            key_id: manifest.key_id,
            public_key_fingerprint: Signer.fingerprint(key),
            public_key_pem: key,
            token_env: env_name,
            token_user: user,
            formulas: manifest.formula_keys,
            license_terms: manifest.formulas.filter_map(&:license_terms_path),
            attribution_file: manifest.attribution_file,
            setup_at: now,
            updated_at: now,
          )
          @trust_store.save(record)
          result
        end
      end

      def update(name, token_env: nil)
        Fontist::RactorSupport.assert_main_ractor!("Fontist foundry update")
        record = @trust_store.load(name)
        token, env_name = Git.resolve_token(token_env || record.token_env)
        user = token_user_for(record.token_user)
        Dir.mktmpdir("fontist-foundry-update") do |tmp|
          checkout = File.join(tmp, "package")
          Git.clone(record.url, checkout, token: token, token_user: user)
          result = Verifier.new(checkout,
                                public_key: record.public_key_pem).call.verify!
          manifest = result.manifest
          manifest_bytes = File.binread(
            File.join(checkout, Manifest::MANIFEST_NAME),
          )
          replace_repo!(record.name, checkout)
          record.version = manifest.version
          record.manifest_sha256 = ::Digest::SHA256.hexdigest(manifest_bytes)
          record.key_id = manifest.key_id
          record.public_key_fingerprint =
            Signer.fingerprint(record.public_key_pem)
          record.formulas = manifest.formula_keys
          record.license_terms =
            manifest.formulas.filter_map(&:license_terms_path)
          record.attribution_file = manifest.attribution_file
          record.token_env ||= env_name
          record.updated_at = Time.now.utc.iso8601
          @trust_store.save(record)
          result
        end
      end

      def remove(name)
        Fontist::RactorSupport.assert_main_ractor!("Fontist foundry remove")
        record = @trust_store.load(name)
        path = repo_path(record.name)
        Fontist::Utils::FileOps.safe_rm_rf(path) if Dir.exist?(path)
        @trust_store.delete(record.name)
        Fontist::Index.rebuild
        record
      end

      private

      def token_user_for(value)
        value.to_s.empty? ? "x-access-token" : value.to_s
      end

      def repo_path(name)
        Foundry.repo_path(name)
      end

      def register!(name, checkout)
        FileUtils.mkdir_p(Fontist.private_formulas_path)
        destination = repo_path(name)
        if Dir.exist?(destination)
          raise Error,
                "Foundry '#{name}' is already set up."
        end

        FileUtils.mv(checkout, destination)
        begin
          Fontist::Index.rebuild
        rescue StandardError
          Fontist::Utils::FileOps.safe_rm_rf(destination)
          raise
        end
      end

      def replace_repo!(name, checkout)
        path = repo_path(name)
        backup_dir = Fontist.formulas_path.dirname.to_s
        backup = File.join(backup_dir,
                           ".foundry-backup-#{Process.pid}-#{rand(1_000_000)}")
        had_old = Dir.exist?(path)
        if had_old
          FileUtils.mkdir_p(backup_dir)
          FileUtils.mv(path, backup)
        end
        begin
          FileUtils.mkdir_p(File.dirname(path))
          FileUtils.mv(checkout, path)
          Fontist::Index.rebuild
        rescue StandardError
          Fontist::Utils::FileOps.safe_rm_rf(path) if Dir.exist?(path)
          FileUtils.mv(backup, path) if had_old && Dir.exist?(backup)
          raise
        end
        Fontist::Utils::FileOps.safe_rm_rf(backup) if had_old
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
