# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"

module Fontist
  module Foundry
    # Verifies a foundry package: manifest signature, per-file checksums,
    # SHA256SUMS, license terms delivery, attribution files, and that no
    # unexpected files or symlinks are present in the package directory.
    class Verifier
      class Result
        attr_reader :manifest, :signature, :public_key_fingerprint,
                    :errors, :file_status, :signature_verified,
                    :checksums_verified

        def initialize(manifest:, signature:, public_key_fingerprint:,
                       errors:, file_status:, signature_verified: false,
                       checksums_verified: false)
          @manifest = manifest
          @signature = signature
          @public_key_fingerprint = public_key_fingerprint
          @errors = errors
          @file_status = file_status
          @signature_verified = signature_verified
          @checksums_verified = checksums_verified
        end

        def success?
          @errors.empty?
        end

        def verify!
          return self if success?

          raise VerificationError, @errors.join("; ")
        end
      end

      def initialize(package_dir, public_key:)
        @dir = package_dir.to_s
        @public_key = Signer.resolve_public_key(public_key)
      end

      def call
        manifest_path = File.join(@dir, Manifest::MANIFEST_NAME)
        unless File.file?(manifest_path)
          raise Error, "Foundry package has no " \
                       "#{Manifest::MANIFEST_NAME}: #{@dir}"
        end

        manifest_bytes = File.binread(manifest_path)
        manifest = parse_manifest!(manifest_bytes, manifest_path)
        errors = []
        signature, fingerprint, signature_verified =
          verify_signature(manifest_bytes, manifest, errors)
        file_status = {}
        actual_hashes = {}
        errors.concat(check_files(manifest, file_status, actual_hashes))
        errors.concat(check_formulas(manifest))
        checksum_errors = check_checksums(manifest, manifest_bytes,
                                          actual_hashes)
        errors.concat(checksum_errors)
        errors.concat(check_unexpected_files(manifest))
        Result.new(
          manifest: manifest,
          signature: signature,
          public_key_fingerprint: fingerprint,
          errors: errors,
          file_status: file_status,
          signature_verified: signature_verified,
          checksums_verified: checksum_errors.empty?,
        )
      end

      private

      def parse_manifest!(bytes, path)
        Manifest.from_yaml(bytes).validate!
      rescue Lutaml::Model::Error => e
        raise Error, "Invalid foundry manifest #{path}: #{e.message}"
      end

      def verify_signature(manifest_bytes, manifest, errors)
        fingerprint = begin
          Signer.fingerprint(@public_key)
        rescue Error => e
          errors << e.message
          nil
        end
        signature_path = File.join(@dir, Manifest::SIGNATURE_NAME)
        unless File.file?(signature_path)
          errors << "Package signature not found: " \
                    "#{Manifest::SIGNATURE_NAME}"
          return [nil, fingerprint, false]
        end

        signature = begin
          Signature.from_json(File.read(signature_path)).validate!
        rescue Lutaml::Model::Error, Error => e
          errors << "Invalid package signature: #{e.message}"
          nil
        end
        return [nil, fingerprint, false] if signature.nil?

        if signature.key_id != manifest.key_id
          errors << "Signature key id #{signature.key_id.inspect} does not " \
                    "match manifest key_id #{manifest.key_id.inspect}"
        end
        verified = Signer.verify?(manifest_bytes, signature,
                                  public_key_pem: @public_key)
        unless verified
          errors << "Manifest signature verification failed"
        end
        [signature, fingerprint,
         verified && signature.key_id == manifest.key_id]
      end

      def check_files(manifest, file_status, actual_hashes)
        errors = []
        manifest.files.each do |entry|
          path = begin
            Paths.resolve(@dir, entry.path)
          rescue Error => e
            file_status[entry.path] = false
            errors << e.message
            next
          end
          if File.symlink?(path) || !File.file?(path)
            file_status[entry.path] = false
            errors << "Missing package file: #{entry.path}"
            next
          end

          actual = ::Digest::SHA256.file(path).hexdigest
          actual_hashes[entry.path] = actual
          checksum_ok = actual == entry.sha256
          size_ok = entry.size.nil? || File.size(path) == entry.size
          file_status[entry.path] = checksum_ok && size_ok
          next if checksum_ok && size_ok

          errors << if checksum_ok
                      "Size mismatch for #{entry.path}"
                    else
                      "Checksum mismatch for #{entry.path}: got #{actual}, " \
                        "expected #{entry.sha256}"
                    end
        end
        errors
      end

      def check_formulas(manifest)
        errors = []
        manifest.formulas.each do |formula|
          errors.concat(check_formula_file(formula))
          errors.concat(check_license_terms(manifest, formula))
        end
        errors
      end

      def check_formula_file(formula)
        path = Paths.resolve(@dir, formula.file)
        return [] unless File.file?(path)

        parsed = Formula.from_yaml(File.binread(path))
        if parsed.name.to_s == formula.name.to_s
          []
        else
          ["Formula #{formula.key} declares name #{parsed.name.inspect}, " \
           "manifest records #{formula.name.inspect}"]
        end
      rescue StandardError => e
        ["Invalid formula #{formula.file}: #{e.message}"]
      end

      def check_license_terms(manifest, formula)
        path = formula.license_terms_path.to_s
        if path.empty?
          return [] unless formula.proprietary?

          return ["Proprietary formula #{formula.key} has no license terms " \
                  "file"]
        end

        entry = manifest.find_file(path)
        if entry.nil? || entry.role != "license_terms"
          return ["License terms file is not recorded for #{formula.key}: " \
                  "#{path}"]
        end
        unless entry.sha256 == formula.license_terms_sha256
          return ["License terms checksum mismatch for #{formula.key}"]
        end

        []
      end

      def check_checksums(manifest, manifest_bytes, actual_hashes)
        errors = []
        checksum_path = File.join(@dir, Manifest::CHECKSUMS_NAME)
        unless File.file?(checksum_path)
          return ["Checksum file not found: #{Manifest::CHECKSUMS_NAME}"]
        end

        checksum_error = nil
        entries = begin
          Checksums.read(checksum_path)
        rescue Error => e
          checksum_error = "Invalid checksum file: #{e.message}"
          nil
        end
        return [checksum_error] if checksum_error

        expected = manifest.file_paths + [Manifest::MANIFEST_NAME,
                                          Manifest::SIGNATURE_NAME]
        actual_hashes_plus = actual_hashes.merge(
          Manifest::MANIFEST_NAME => ::Digest::SHA256.hexdigest(manifest_bytes),
        )
        signature_path = File.join(@dir, Manifest::SIGNATURE_NAME)
        if File.file?(signature_path)
          actual_hashes_plus[Manifest::SIGNATURE_NAME] =
            ::Digest::SHA256.file(signature_path).hexdigest
        end

        expected.each do |path|
          unless entries.key?(path)
            errors << "SHA256SUMS is missing #{path}"
            next
          end
          actual = actual_hashes_plus[path]
          if actual.nil?
            errors << "SHA256SUMS references a missing file: #{path}"
            next
          end
          next if entries[path] == actual

          errors << "SHA256SUMS digest mismatch for #{path}: got " \
                    "#{entries[path]}, expected #{actual}"
        end
        (entries.keys - expected).each do |path|
          errors << "SHA256SUMS lists unexpected file: #{path}"
        end
        errors
      end

      def check_unexpected_files(manifest)
        allowed = manifest.file_paths + [Manifest::MANIFEST_NAME,
                                         Manifest::SIGNATURE_NAME,
                                         Manifest::CHECKSUMS_NAME]
        errors = []
        root = Pathname.new(@dir)
        Dir.glob(File.join(@dir, "**", "*"), File::FNM_DOTMATCH)
          .sort.each do |path|
          relative = Pathname.new(path).relative_path_from(root)
            .to_s.tr("\\", "/")
          next if top_level_path?(relative)
          next if relative == ".git" || relative.start_with?(".git/")

          if File.symlink?(path)
            errors << "Unexpected symlink in package: #{relative}"
            next
          end
          next if File.directory?(path)
          next if allowed.include?(relative)

          errors << "Unexpected file in package: #{relative}"
        end
        errors
      end

      def top_level_path?(relative)
        %w[. ..].include?(relative)
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
