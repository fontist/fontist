# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "lutaml/model"

module Fontist
  module Provenance
    # SHA-256 (and, for source dependencies, git commit) digest as it appears
    # in an in-toto/SLSA provenance statement.
    class Digest < Lutaml::Model::Serializable
      attribute :sha256, :string
      attribute :git_commit, :string

      key_value do
        map "sha256", to: :sha256, render_nil: false
        map "gitCommit", to: :git_commit, render_nil: false
      end

      def self.for_file(path)
        new(sha256: ::Digest::SHA256.file(path).hexdigest)
      end
    end

    class Subject < Lutaml::Model::Serializable
      attribute :name, :string
      attribute :digest, Digest

      key_value do
        map "name", to: :name
        map "digest", to: :digest
      end

      def self.for_file(path, name: nil)
        new(name: name || File.basename(path), digest: Digest.for_file(path))
      end
    end

    class Builder < Lutaml::Model::Serializable
      attribute :id, :string
      attribute :version, :string

      key_value do
        map "id", to: :id
        map "version", to: :version, render_nil: false
      end
    end

    class RunMetadata < Lutaml::Model::Serializable
      attribute :invocation_id, :string

      key_value do
        map "invocationId", to: :invocation_id, render_nil: false
      end
    end

    class RunDetails < Lutaml::Model::Serializable
      attribute :builder, Builder
      attribute :metadata, RunMetadata

      key_value do
        map "builder", to: :builder
        map "metadata", to: :metadata, render_nil: false
      end
    end

    class ExternalParameters < Lutaml::Model::Serializable
      attribute :workflow, :string
      attribute :ref, :string
      attribute :repository, :string
      attribute :event_name, :string
      attribute :release_tag, :string

      key_value do
        map "workflow", to: :workflow, render_nil: false
        map "ref", to: :ref, render_nil: false
        map "repository", to: :repository, render_nil: false
        map "eventName", to: :event_name, render_nil: false
        map "releaseTag", to: :release_tag, render_nil: false
      end
    end

    class InternalParameters < Lutaml::Model::Serializable
      attribute :run_id, :string
      attribute :run_attempt, :string

      key_value do
        map "runId", to: :run_id, render_nil: false
        map "runAttempt", to: :run_attempt, render_nil: false
      end
    end

    class ResolvedDependency < Lutaml::Model::Serializable
      attribute :uri, :string
      attribute :digest, Digest

      key_value do
        map "uri", to: :uri
        map "digest", to: :digest
      end
    end

    class BuildDefinition < Lutaml::Model::Serializable
      attribute :build_type, :string
      attribute :external_parameters, ExternalParameters
      attribute :internal_parameters, InternalParameters
      attribute :resolved_dependencies, ResolvedDependency, collection: true,
                                                            default: []

      key_value do
        map "buildType", to: :build_type
        map "externalParameters", to: :external_parameters
        map "internalParameters", to: :internal_parameters,
                                  render_nil: false
        map "resolvedDependencies", to: :resolved_dependencies
      end
    end

    class SlsaProvenance < Lutaml::Model::Serializable
      attribute :build_definition, BuildDefinition
      attribute :run_details, RunDetails

      key_value do
        map "buildDefinition", to: :build_definition
        map "runDetails", to: :run_details
      end
    end

    # An in-toto v1 Statement whose predicate is SLSA v1 build provenance.
    class Statement < Lutaml::Model::Serializable
      STATEMENT_TYPE = "https://in-toto.io/Statement/v1".freeze
      PREDICATE_TYPE = "https://slsa.dev/provenance/v1".freeze

      attribute :type_uri, :string
      attribute :subject, Subject, collection: true, default: []
      attribute :predicate_type, :string
      attribute :predicate, SlsaProvenance

      key_value do
        map "_type", to: :type_uri
        map "subject", to: :subject
        map "predicateType", to: :predicate_type
        map "predicate", to: :predicate
      end

      class << self
        # Read a provenance statement from either a plain SLSA statement JSON
        # file or a Sigstore bundle (as produced by actions/attest and
        # cosign), whose DSSE payload is the in-toto statement.
        def load(path)
          unless File.file?(path)
            raise Error,
                  "Provenance record not found: #{path}"
          end

          document = Fontist::JSON.parse(File.read(path))
          if document.is_a?(Hash) && document["dsseEnvelope"].is_a?(Hash)
            payload = document.dig("dsseEnvelope", "payload").to_s
            document = Fontist::JSON.parse(payload.unpack1("m"))
          end
          from_json(Fontist::JSON.dump(document)).validate!
        rescue Fontist::JSON::Error, Lutaml::Model::Error => e
          raise Error, "Invalid provenance record #{path}: #{e.message}"
        end
      end

      def validate!
        unless type_uri == STATEMENT_TYPE
          raise Error,
                "Unsupported provenance statement type: #{type_uri.inspect}"
        end
        unless predicate_type == PREDICATE_TYPE
          raise Error, "Unsupported provenance predicate type: " \
                       "#{predicate_type.inspect}"
        end
        if Array(subject).empty?
          raise Error, "Provenance statement has no subjects."
        end

        Array(subject).each do |entry|
          next if entry.name && entry.digest&.sha256.to_s
            .match?(/\A[0-9a-f]{64}\z/)

          raise Error, "Provenance subject has no sha256 digest: " \
                       "#{entry.name.inspect}"
        end
        self
      end

      def external_parameters
        predicate&.build_definition&.external_parameters
      end

      def resolved_dependencies
        predicate&.build_definition&.resolved_dependencies || []
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
