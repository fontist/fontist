# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "lutaml/model"

module Fontist
  # Build provenance records for release artifacts: in-toto/SLSA v1 build
  # provenance statements (fontist/fontist#691), plus verification of those
  # statements, Sigstore bundles and SHA256SUMS files.
  module Provenance
    class Error < Errors::GeneralError; end

    # SLSA GitHub Actions build type for a workflow run
    # (https://slsa-framework.github.io/github-actions-buildtypes/workflow/v1).
    BUILD_TYPE = "https://slsa-framework.github.io/github-actions-buildtypes/workflow/v1".freeze
    BUILDER_ID = "https://github.com/actions/runner/github-hosted".freeze

    autoload :Digest, "#{__dir__}/provenance/models"
    autoload :Subject, "#{__dir__}/provenance/models"
    autoload :Builder, "#{__dir__}/provenance/models"
    autoload :RunMetadata, "#{__dir__}/provenance/models"
    autoload :RunDetails, "#{__dir__}/provenance/models"
    autoload :ExternalParameters, "#{__dir__}/provenance/models"
    autoload :InternalParameters, "#{__dir__}/provenance/models"
    autoload :ResolvedDependency, "#{__dir__}/provenance/models"
    autoload :BuildDefinition, "#{__dir__}/provenance/models"
    autoload :SlsaProvenance, "#{__dir__}/provenance/models"
    autoload :Statement, "#{__dir__}/provenance/models"
    autoload :Verifier, "#{__dir__}/provenance/verifier"

    class << self
      # Build an in-toto/SLSA v1 provenance statement for +artifacts+ and
      # write it as JSON to +output+.
      def generate(artifacts:, output:, repository:, revision:, ref: nil,
                   workflow: nil, event_name: nil, run_id: nil,
                   run_attempt: nil, release_tag: nil)
        paths = Array(artifacts)
        raise Error, "No artifacts given." if paths.empty?

        subjects = paths.map do |path|
          raise Error, "Artifact not found: #{path}" unless File.file?(path)

          Subject.for_file(path)
        end
        duplicates = subjects.map(&:name).tally.select { |_, count| count > 1 }
        if duplicates.any?
          raise Error, "Artifact names must be unique: " \
                       "#{duplicates.keys.join(', ')}"
        end

        statement = build_statement(
          subjects: subjects,
          repository: repository,
          revision: revision,
          ref: ref,
          workflow: workflow,
          event_name: event_name,
          run_id: run_id,
          run_attempt: run_attempt,
          release_tag: release_tag,
        )
        write(statement, output)
        statement
      end

      def build_statement(subjects:, repository:, revision:, ref: nil,
                          workflow: nil, event_name: nil, run_id: nil,
                          run_attempt: nil, release_tag: nil)
        if repository.to_s.empty?
          raise Error, "A source repository is required for provenance."
        end
        if revision.to_s.empty?
          raise Error, "A source revision is required for provenance."
        end

        external = ExternalParameters.new(
          workflow: workflow,
          ref: ref,
          repository: repository,
          event_name: event_name,
          release_tag: release_tag,
        )
        internal = InternalParameters.new(
          run_id: run_id&.to_s,
          run_attempt: run_attempt&.to_s,
        )
        dependency = ResolvedDependency.new(
          uri: dependency_uri(repository, revision, ref),
          digest: Digest.new(git_commit: revision.to_s),
        )
        run_details = RunDetails.new(
          builder: Builder.new(id: BUILDER_ID),
          metadata: RunMetadata.new(
            invocation_id: invocation_id(repository, run_id, run_attempt),
          ),
        )
        predicate = SlsaProvenance.new(
          build_definition: BuildDefinition.new(
            build_type: BUILD_TYPE,
            external_parameters: external,
            internal_parameters: internal,
            resolved_dependencies: [dependency],
          ),
          run_details: run_details,
        )
        Statement.new(
          type_uri: Statement::STATEMENT_TYPE,
          subject: subjects,
          predicate_type: Statement::PREDICATE_TYPE,
          predicate: predicate,
        ).validate!
      end

      def write(statement, output)
        dir = File.dirname(File.expand_path(output))
        FileUtils.mkdir_p(dir) unless dir.empty?
        File.write(output, "#{Fontist::JSON.pretty(statement.to_hash)}\n")
        output
      end

      # Verify artifacts against a provenance record. The record is either
      # an in-toto/SLSA statement (or Sigstore bundle carrying one), or a
      # sha256sum-format checksum file.
      def verify(record_path, artifacts:, expected_commit: nil,
                 expected_repository: nil)
        if statement_file?(record_path)
          Verifier.statement(
            record_path, artifacts: artifacts,
                         expected_commit: expected_commit,
                         expected_repository: expected_repository
          )
        else
          Verifier.checksums(record_path, artifacts: artifacts)
        end
      end

      def statement_file?(path)
        return false unless File.file?(path)

        File.read(path).lstrip.start_with?("{")
      rescue StandardError
        false
      end

      private

      def dependency_uri(repository, revision, ref)
        repo = repository.to_s
        base = repo.match?(%r{\Ahttps?://}) ? repo : "https://github.com/#{repo}"
        suffix = ref.to_s.empty? ? revision : ref
        "git+#{base}@#{suffix}"
      end

      def invocation_id(repository, run_id, run_attempt)
        return unless repository && run_id

        attempt = run_attempt.to_s.empty? ? "1" : run_attempt
        "https://github.com/#{repository}/actions/runs/#{run_id}/attempts/#{attempt}"
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
