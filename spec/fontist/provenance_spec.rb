require "spec_helper"
require "digest"
require "fileutils"

RSpec.describe Fontist::Provenance do
  include_context "fresh home"

  let(:work_dir) do
    File.join(temp_dir, "provenance").tap { |dir| FileUtils.mkdir_p(dir) }
  end
  let(:artifact) do
    File.join(work_dir, "fontist-1.2.3.gem").tap do |path|
      File.binwrite(path, "gem bytes")
    end
  end
  let(:revision) { "a" * 40 }
  let(:statement_path) { File.join(work_dir, "provenance.json") }

  def generate_statement(artifacts: [artifact], **overrides)
    described_class.generate(
      artifacts: artifacts,
      output: statement_path,
      repository: "fontist/fontist",
      revision: revision,
      ref: "refs/heads/main",
      workflow: ".github/workflows/release.yml",
      event_name: "push",
      run_id: "12345",
      run_attempt: "2",
      release_tag: "v1.2.3",
      **overrides,
    )
  end

  def sha256sums(entries)
    path = File.join(work_dir, "SHA256SUMS")
    lines = entries.map do |relative, digest|
      "#{digest}  #{relative}"
    end
    File.write(path, "#{lines.join("\n")}\n")
    path
  end

  describe ".generate" do
    it "writes an in-toto SLSA v1 build provenance statement" do
      statement = generate_statement

      expect(File).to exist(statement_path)
      json = Fontist::JSON.parse(File.read(statement_path))
      expect(json["_type"]).to eq("https://in-toto.io/Statement/v1")
      expect(json["predicateType"]).to eq("https://slsa.dev/provenance/v1")
      expect(json["subject"]).to eq(
        [
          {
            "name" => "fontist-1.2.3.gem",
            "digest" => {
              "sha256" => Digest::SHA256.file(artifact).hexdigest,
            },
          },
        ],
      )
      predicate = json["predicate"]
      definition = predicate["buildDefinition"]
      expect(definition["buildType"]).to eq(described_class::BUILD_TYPE)
      expect(definition["externalParameters"]).to eq(
        "workflow" => ".github/workflows/release.yml",
        "ref" => "refs/heads/main",
        "repository" => "fontist/fontist",
        "eventName" => "push",
        "releaseTag" => "v1.2.3",
      )
      expect(definition["internalParameters"]).to eq(
        "runId" => "12345",
        "runAttempt" => "2",
      )
      expect(definition["resolvedDependencies"]).to eq(
        [
          {
            "uri" => "git+https://github.com/fontist/fontist@refs/heads/main",
            "digest" => { "gitCommit" => revision },
          },
        ],
      )
      expect(predicate["runDetails"]).to eq(
        "builder" => { "id" => described_class::BUILDER_ID },
        "metadata" => {
          "invocationId" =>
            "https://github.com/fontist/fontist/actions/runs/12345/attempts/2",
        },
      )
      expect(statement).to be_a(described_class::Statement)
      expect(statement.validate!).to eq(statement)
    end

    it "uses the commit as dependency URI when no ref is given" do
      generate_statement(ref: nil, workflow: nil, event_name: nil,
                         run_id: nil, run_attempt: nil, release_tag: nil)
      statement = described_class::Statement.load(statement_path)
      expect(statement.resolved_dependencies.first.uri)
        .to eq("git+https://github.com/fontist/fontist@#{revision}")
      expect(statement.external_parameters.workflow).to be_nil
      expect(statement.predicate.run_details.metadata).to be_nil
    end

    it "accepts multiple artifacts and an HTTP repository URL" do
      second = File.join(work_dir, "fontist-1.2.3-x86_64-linux.gem")
      File.binwrite(second, "platform gem")
      generate_statement(artifacts: [artifact, second],
                         repository: "https://example.com/fontist/fontist")
      statement = described_class::Statement.load(statement_path)
      expect(statement.subject.map(&:name))
        .to contain_exactly("fontist-1.2.3.gem",
                            "fontist-1.2.3-x86_64-linux.gem")
      expect(statement.resolved_dependencies.first.uri)
        .to eq("git+https://example.com/fontist/fontist@refs/heads/main")
    end

    it "rejects missing artifacts, duplicates and missing source" do
      expect do
        generate_statement(artifacts: [File.join(work_dir, "nope.gem")])
      end
        .to raise_error(Fontist::Provenance::Error, /Artifact not found/)
      duplicate = File.join(temp_dir, "other", "fontist-1.2.3.gem")
      FileUtils.mkdir_p(File.dirname(duplicate))
      File.write(duplicate, "other")
      expect { generate_statement(artifacts: [artifact, duplicate]) }
        .to raise_error(Fontist::Provenance::Error, /unique/)
      expect { generate_statement(repository: "") }
        .to raise_error(Fontist::Provenance::Error, /source repository/)
      expect { generate_statement(revision: nil) }
        .to raise_error(Fontist::Provenance::Error, /source revision/)
      expect do
        described_class.generate(artifacts: [], output: statement_path,
                                 repository: "fontist/fontist",
                                 revision: revision)
      end
        .to raise_error(Fontist::Provenance::Error, /No artifacts/)
    end
  end

  describe "statement validation and loading" do
    it "rejects a statement with an unsupported type, predicate or subject" do
      generate_statement
      json = Fontist::JSON.parse(File.read(statement_path))

      wrong_type = json.merge("_type" => "https://example.com/statement")
      expect { described_class::Statement.from_json(Fontist::JSON.dump(wrong_type)).validate! }
        .to raise_error(Fontist::Provenance::Error,
                        /Unsupported provenance statement type/)

      wrong_predicate = json.merge("predicateType" => "https://example.com/p")
      expect { described_class::Statement.from_json(Fontist::JSON.dump(wrong_predicate)).validate! }
        .to raise_error(Fontist::Provenance::Error,
                        /Unsupported provenance predicate/)

      no_subjects = json.merge("subject" => [])
      expect { described_class::Statement.from_json(Fontist::JSON.dump(no_subjects)).validate! }
        .to raise_error(Fontist::Provenance::Error, /no subjects/)

      bad_digest = json.merge(
        "subject" => [{ "name" => "a.gem", "digest" => { "sha256" => "abc" } }],
      )
      expect { described_class::Statement.from_json(Fontist::JSON.dump(bad_digest)).validate! }
        .to raise_error(Fontist::Provenance::Error, /no sha256 digest/)
    end

    it "loads a statement from a Sigstore bundle DSSE envelope" do
      statement = generate_statement
      bundle = {
        "mediaType" => "application/vnd.dev.sigstore.bundle+json;version=0.3",
        "dsseEnvelope" => {
          "payloadType" => "application/vnd.in-toto+json",
          "payload" => [Fontist::JSON.dump(statement.to_hash)].pack("m0"),
          "signatures" => [],
        },
      }
      bundle_path = File.join(work_dir, "attestation.sigstore.json")
      File.write(bundle_path, Fontist::JSON.dump(bundle))

      loaded = described_class::Statement.load(bundle_path)
      expect(loaded).to be_a(described_class::Statement)
      expect(loaded.subject.first.name).to eq("fontist-1.2.3.gem")
      expect(described_class.verify(bundle_path, artifacts: work_dir).success?)
        .to be true
    end

    it "raises a clear error for a missing or malformed record" do
      expect do
        described_class::Statement.load(File.join(work_dir, "missing.json"))
      end
        .to raise_error(Fontist::Provenance::Error, /not found/)
      malformed = File.join(work_dir, "malformed.json")
      File.write(malformed, "{not json")
      expect { described_class::Statement.load(malformed) }
        .to raise_error(Fontist::Provenance::Error, /Invalid provenance record/)
    end
  end

  describe ".verify" do
    it "verifies artifacts against a provenance statement" do
      generate_statement

      result = described_class.verify(
        statement_path,
        artifacts: work_dir,
        expected_commit: revision,
        expected_repository: "fontist/fontist",
      )
      expect(result).to be_success
      expect(result.checked).to eq(1)
      expect(result.errors).to be_empty
    end

    it "detects a tampered or missing artifact" do
      generate_statement
      File.binwrite(artifact, "tampered")

      result = described_class.verify(statement_path, artifacts: work_dir)
      expect(result).not_to be_success
      expect(result.errors.first)
        .to match(/Checksum mismatch for fontist-1.2.3.gem/)

      File.delete(artifact)
      missing = described_class.verify(statement_path, artifacts: work_dir)
      expect(missing.errors).to include("Missing artifact: fontist-1.2.3.gem")
    end

    it "checks the expected source repository and commit" do
      generate_statement

      bad_commit = described_class.verify(
        statement_path, artifacts: work_dir, expected_commit: "b" * 40
      )
      expect(bad_commit).not_to be_success
      expect(bad_commit.errors.first)
        .to match(/no source dependency at commit/)

      bad_repo = described_class.verify(
        statement_path, artifacts: work_dir,
                        expected_repository: "other/repo"
      )
      expect(bad_repo).not_to be_success
      expect(bad_repo.errors.first).to match(/does not match "other\/repo"/)
    end

    it "resolves a subject with a path prefix by its basename" do
      subject = described_class::Subject.new(
        name: "pkg/fontist-1.2.3.gem",
        digest: described_class::Digest.for_file(artifact),
      )
      statement = described_class.build_statement(
        subjects: [subject],
        repository: "fontist/fontist",
        revision: revision,
      )
      path = File.join(work_dir, "prefixed.json")
      described_class.write(statement, path)

      result = described_class.verify(path, artifacts: work_dir)
      expect(result).to be_success
    end

    it "verifies a SHA256SUMS file" do
      checksums = sha256sums(
        "fontist-1.2.3.gem" => Digest::SHA256.file(artifact).hexdigest,
      )

      result = described_class.verify(checksums, artifacts: work_dir)
      expect(result).to be_success
      expect(result.checked).to eq(1)

      File.binwrite(artifact, "tampered")
      bad = described_class.verify(checksums, artifacts: work_dir)
      expect(bad).not_to be_success
      expect(bad.errors.first).to match(/Checksum mismatch/)
    end

    it "rejects malformed checksum files and unsafe paths" do
      malformed = File.join(work_dir, "bad-sums")
      File.write(malformed, "not-a-checksum\n")
      result = described_class.verify(malformed, artifacts: work_dir)
      expect(result.errors.first).to match(/Malformed checksum line 1/)

      unsafe = File.join(work_dir, "unsafe-sums")
      File.write(unsafe, "#{'a' * 64}  ../escape.gem\n")
      unsafe_result = described_class.verify(unsafe, artifacts: work_dir)
      expect(unsafe_result.errors.first).to match(/Unsafe checksum path/)

      empty = File.join(work_dir, "empty-sums")
      File.write(empty, "")
      expect(described_class.verify(empty, artifacts: work_dir).errors.first)
        .to match(/No checksum entries/)

      missing = described_class.verify(File.join(work_dir, "gone"),
                                       artifacts: work_dir)
      expect(missing.errors.first).to match(/Checksum file not found/)
    end
  end

  describe "CLI" do
    it "generates and verifies a statement" do
      status = Fontist::CLI.start(
        [
          "provenance", "generate", artifact,
          "--output", statement_path,
          "--repository", "fontist/fontist",
          "--revision", revision,
          "--ref", "refs/heads/main",
          "--workflow", ".github/workflows/release.yml",
          "--event", "push",
          "--run-id", "12345"
        ],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(File).to exist(statement_path)

      status = Fontist::CLI.start(
        ["provenance", "verify", statement_path,
         "--artifacts", work_dir,
         "--commit", revision,
         "--repository", "fontist/fontist"],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)

      File.binwrite(artifact, "tampered")
      status = Fontist::CLI.start(
        ["provenance", "verify", statement_path,
         "--artifacts", work_dir],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
    end

    it "reports usage errors" do
      status = Fontist::CLI.start(
        ["provenance", "generate", artifact,
         "--output", statement_path,
         "--repository", "",
         "--revision", ""],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)

      status = Fontist::CLI.start(
        ["provenance", "verify", statement_path],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
    end
  end
end
