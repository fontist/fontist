# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"

module Fontist
  module Provenance
    # Local verification of provenance records against artifact files.
    #
    # A record is either a plain in-toto/SLSA statement JSON, a Sigstore
    # bundle whose DSSE payload is such a statement, or a sha256sum-format
    # checksum file. Cryptographic verification of the Sigstore signature is
    # performed by `gh attestation verify` or `cosign verify-blob` in the
    # release workflows; this class checks the integrity and identity claims
    # in the statement itself, which needs no external tool.
    class Verifier
      class Result
        attr_reader :errors, :checked, :kind

        def initialize(errors:, checked:, kind:)
          @errors = errors
          @checked = checked
          @kind = kind
        end

        def success?
          @errors.empty?
        end
        alias verified? success?
      end

      class << self
        def statement(path, artifacts:, expected_commit: nil,
                      expected_repository: nil)
          errors = []
          checked = 0
          begin
            record = Statement.load(path)
          rescue Error => e
            return Result.new(errors: [e.message], checked: 0,
                              kind: :statement)
          end

          errors.concat(check_source(record, expected_commit,
                                     expected_repository))
          Array(record.subject).each do |subject|
            checked += 1
            errors.concat(check_artifact(artifacts, subject))
          end
          Result.new(errors: errors, checked: checked, kind: :statement)
        end

        def checksums(path, artifacts:)
          errors = []
          entries = []
          unless File.file?(path)
            return Result.new(errors: ["Checksum file not found: #{path}"],
                              checked: 0, kind: :checksums)
          end

          File.read(path).each_line.with_index(1) do |line, index|
            text = line.strip
            next if text.empty? || text.start_with?("#")

            match = text.match(/\A([0-9a-fA-F]{64})[ \t]+\*?(.+)\z/)
            unless match
              errors << "Malformed checksum line #{index} in #{path}"
              next
            end
            entries << [match[1].downcase, match[2].strip]
          end

          if entries.empty? && errors.empty?
            errors << "No checksum entries in #{path}"
          end

          entries.each do |digest, relative|
            if safe_relative?(relative)
              file = File.join(artifacts.to_s, relative)
              if File.file?(file)
                actual = ::Digest::SHA256.file(file).hexdigest
                unless actual == digest
                  errors << "Checksum mismatch for #{relative}: " \
                            "got #{actual}, expected #{digest}"
                end
              else
                errors << "Missing artifact: #{relative}"
              end
            else
              errors << "Unsafe checksum path: #{relative.inspect}"
            end
          end
          Result.new(errors: errors, checked: entries.size, kind: :checksums)
        end

        private

        def check_source(record, expected_commit, expected_repository)
          errors = []
          if expected_repository &&
              record.external_parameters&.repository != expected_repository
            errors << "Provenance repository " \
                      "#{record.external_parameters&.repository.inspect} " \
                      "does not match #{expected_repository.inspect}"
          end
          if expected_commit &&
              record.resolved_dependencies.none? do |dependency|
                dependency.digest&.git_commit == expected_commit
              end
            errors << "Provenance has no source dependency at commit " \
                      "#{expected_commit}"
          end
          errors
        end

        def check_artifact(artifacts, subject)
          dir = artifacts.to_s
          unless File.directory?(dir)
            return ["Artifacts directory not found: #{dir}"]
          end

          candidate = resolve_artifact(dir, subject.name)
          unless candidate
            return ["Missing artifact: #{subject.name}"]
          end

          actual = ::Digest::SHA256.file(candidate).hexdigest
          return [] if actual == subject.digest.sha256

          ["Checksum mismatch for #{subject.name}: " \
           "got #{actual}, expected #{subject.digest.sha256}"]
        end

        # in-toto subject names may carry a path prefix (an attestation built
        # from pkg/*.gem keeps the relative path); accept either that path or
        # the basename inside the artifacts directory.
        def resolve_artifact(dir, name)
          [name.to_s, File.basename(name.to_s)].uniq.each do |relative|
            next unless safe_relative?(relative)

            path = File.join(dir, relative)
            return path if File.file?(path)
          end
          nil
        end

        def safe_relative?(path)
          return false if path.to_s.empty?
          return false if path.start_with?("/")

          path.split("/").none? do |part|
            part.empty? || part == "." || part == ".."
          end
        end
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
