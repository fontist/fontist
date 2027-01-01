# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable-next Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
module Fontist
  class ProvenanceCLI < Thor
    include CLI::ClassOptions

    desc "generate ARTIFACT...",
         "Write SLSA-style build provenance metadata for artifacts"
    option :output, type: :string, required: true, aliases: :o,
                    desc: "Output JSON file"
    option :repository, type: :string,
                        desc: "Source repository (owner/name or URL)"
    option :revision, type: :string, desc: "Source commit SHA"
    option :ref, type: :string, desc: "Source git ref"
    option :workflow, type: :string, desc: "Build workflow file"
    option :event, type: :string, desc: "Triggering event name"
    option :run_id, type: :string, desc: "Build run id"
    option :run_attempt, type: :string, desc: "Build run attempt"
    option :release_tag, type: :string, desc: "Release tag"
    def generate(*artifacts)
      handle_class_options(options)
      if artifacts.empty?
        return provenance_error("Please specify at least one artifact.")
      end

      repository = options[:repository] || ENV.fetch("GITHUB_REPOSITORY", nil)
      revision = options[:revision] || ENV.fetch("GITHUB_SHA", nil)
      statement = Fontist::Provenance.generate(
        artifacts: artifacts,
        output: options[:output],
        repository: repository,
        revision: revision,
        ref: options[:ref] || ENV.fetch("GITHUB_REF", nil),
        workflow: options[:workflow],
        event_name: options[:event] || ENV.fetch("GITHUB_EVENT_NAME", nil),
        run_id: options[:run_id] || ENV.fetch("GITHUB_RUN_ID", nil),
        run_attempt: options[:run_attempt] ||
          ENV.fetch("GITHUB_RUN_ATTEMPT", nil),
        release_tag: options[:release_tag],
      )
      Fontist.ui.success(
        "Provenance for #{statement.subject.size} artifact(s) written to " \
        "#{options[:output]}",
      )
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      provenance_error(e.message)
    end

    desc "verify RECORD",
         "Verify artifacts against a provenance statement or SHA256SUMS"
    option :artifacts, type: :string,
                       desc: "Directory containing the artifacts"
    option :commit, type: :string, desc: "Expected source commit SHA"
    option :repository, type: :string, desc: "Expected source repository"
    def verify(record)
      handle_class_options(options)
      unless options[:artifacts]
        return provenance_error("Please specify --artifacts DIR.")
      end

      result = Fontist::Provenance.verify(
        record,
        artifacts: options[:artifacts],
        expected_commit: options[:commit],
        expected_repository: options[:repository],
      )
      if result.success?
        Fontist.ui.success(
          "Verified #{result.checked} artifact(s) from #{record}",
        )
        CLI::STATUS_SUCCESS
      else
        result.errors.each { |message| Fontist.ui.error(message) }
        CLI::STATUS_UNKNOWN_ERROR
      end
    end

    private

    def provenance_error(message)
      Fontist.ui.error(message)
      CLI::STATUS_UNKNOWN_ERROR
    end
  end
end
