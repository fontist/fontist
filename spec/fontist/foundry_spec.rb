require "spec_helper"
require "digest"
require "fileutils"
require "open3"

RSpec.describe Fontist::Foundry do
  include_context "fresh home"

  let(:sample_source) do
    File.expand_path("../../examples/foundry_sample", __dir__)
  end
  let(:work_dir) do
    File.join(temp_dir, "foundry").tap { |dir| FileUtils.mkdir_p(dir) }
  end
  let(:keys) { Fontist::Foundry::Signer.generate(algorithm: "ed25519") }
  let(:key_path) do
    File.join(work_dir, "signing-key.pem").tap do |path|
      File.write(path, keys.private_key_pem)
    end
  end
  let(:public_path) do
    File.join(work_dir, "public-key.pem").tap do |path|
      File.write(path, keys.public_key_pem)
    end
  end

  around do |example|
    keys_to_save = %w[
      GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
      FONTIST_FOUNDRY_TOKEN GITHUB_TOKEN FONTIST_TEST_FOUNDRY_TOKEN
    ]
    saved = keys_to_save.to_h { |name| [name, ENV.fetch(name, nil)] }
    ENV["GIT_AUTHOR_NAME"] = "Test"
    ENV["GIT_AUTHOR_EMAIL"] = "test@example.com"
    ENV["GIT_COMMITTER_NAME"] = "Test"
    ENV["GIT_COMMITTER_EMAIL"] = "test@example.com"
    %w[FONTIST_FOUNDRY_TOKEN GITHUB_TOKEN FONTIST_TEST_FOUNDRY_TOKEN]
      .each { |name| ENV.delete(name) }
    example.run
  ensure
    saved.each do |name, value|
      value.nil? ? ENV.delete(name) : ENV[name] = value
    end
  end

  def git(*args, chdir: nil)
    options = {}
    options[:chdir] = chdir if chdir
    out, err, status = Open3.capture3("git", *args, **options)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?

    out
  end

  def create_bare_repo(path)
    git("init", "--bare", "--quiet", path)
    path
  end

  def build_package(output, source: sample_source, key: key_path,
                    created_at: "2026-12-31T00:00:00Z")
    Fontist::Foundry.build(
      source,
      output_dir: output,
      signing_key: key,
      created_at: created_at,
    )
  end

  def copy_sample_source(destination)
    FileUtils.mkdir_p(destination)
    %w[foundry.yaml formulas terms].each do |entry|
      FileUtils.cp_r(File.join(sample_source, entry),
                     File.join(destination, entry))
    end
    destination
  end

  def sample_formula(name)
    File.read(File.join(sample_source, "formulas", name))
  end

  def sample_term(name)
    File.read(File.join(sample_source, "terms", name))
  end

  def foundry_yaml(version: "1.0.0", formulas: nil, terms: nil)
    lines = [
      "schema_version: 1",
      "name: acme-foundry",
      "title: Acme Type Foundry",
      "version: #{version}",
    ]
    lines << "license_terms: #{terms}" if terms
    lines << "formulas:"
    formulas.each do |key, file, license_terms, attribution|
      lines << "  - key: #{key}"
      lines << "    file: #{file}"
      lines << "    license_terms: #{license_terms}" if license_terms
      lines << "    attribution: \"#{attribution}\"" if attribution
    end
    "#{lines.join("\n")}\n"
  end

  def minimal_source(dir, version: "1.0.0")
    FileUtils.mkdir_p(File.join(dir, "formulas"))
    FileUtils.mkdir_p(File.join(dir, "terms"))
    File.write(File.join(dir, "formulas", "acme_display.yml"),
               sample_formula("acme_display.yml"))
    File.write(File.join(dir, "terms", "acme-display-license.txt"),
               sample_term("acme-display-license.txt"))
    File.write(
      File.join(dir, "foundry.yaml"),
      foundry_yaml(
        version: version,
        formulas: [["acme_display", "formulas/acme_display.yml",
                    "terms/acme-display-license.txt",
                    "Copyright (c) 2026 Acme Type Foundry."]],
      ),
    )
    dir
  end

  describe Fontist::Foundry::Signer do
    it "generates, signs and verifies with Ed25519, RSA and ECDSA keys" do
      %w[ed25519 rsa-sha256 ecdsa-sha256].each do |algorithm|
        pair = described_class.generate(algorithm: algorithm)
        signature = described_class.sign("manifest bytes",
                                         private_key_pem: pair.private_key_pem)
        expect(signature.algorithm).to eq(algorithm)
        expect(signature.key_id).to eq(pair.key_id)
        expect(described_class.fingerprint(pair.public_key_pem))
          .to eq(pair.key_id)
        expect(
          described_class.verify?("manifest bytes", signature,
                                  public_key_pem: pair.public_key_pem),
        ).to be true
        expect(
          described_class.verify?("tampered", signature,
                                  public_key_pem: pair.public_key_pem),
        ).to be false
      end
      expect { described_class.generate(algorithm: "md5") }
        .to raise_error(Fontist::Foundry::Error,
                        /Unsupported signing algorithm/)
    end
  end

  describe Fontist::Foundry::Builder do
    it "builds a signed, checksummed package with terms and attribution" do
      output = File.join(work_dir, "dist")
      manifest = build_package(output)

      expect(manifest.name).to eq("acme-foundry")
      expect(manifest.version).to eq("1.0.0")
      expect(manifest.formula_keys).to contain_exactly("acme_display",
                                                       "acme_text")
      expect(manifest.files.map(&:role).uniq)
        .to contain_exactly("formula", "license_terms", "attribution")
      expect(File).to exist(File.join(output, "manifest.yaml"))
      expect(File).to exist(File.join(output, "manifest.yaml.sig"))
      expect(File).to exist(File.join(output, "SHA256SUMS"))
      expect(File).to exist(File.join(output, "ATTRIBUTION.md"))
      expect(File).to exist(File.join(output, "attribution.yaml"))
      expect(File).to exist(File.join(output, "licenses",
                                      "acme_display.txt"))

      display = manifest.formulas.find do |formula|
        formula.key == "acme_display"
      end
      expect(display.name).to eq("Acme Display")
      expect(display.license_type).to eq("proprietary")
      expect(display.spdx_license).to eq("LicenseRef-Acme-Commercial")
      expect(display.license_terms_path).to eq("licenses/acme_display.txt")
      expect(display.attribution).to include("Acme Type Foundry")
      expect(display.fonts).to include("Acme Display")
      expect(display.sha256).to match(/\A[0-9a-f]{64}\z/)

      checksums = Fontist::Foundry::Checksums.verify!(
        File.join(output, "SHA256SUMS"), output
      )
      expect(checksums.keys).to include(
        "manifest.yaml", "manifest.yaml.sig",
        "formulas/acme_display.yml", "licenses/acme_display.txt",
        "ATTRIBUTION.md", "attribution.yaml"
      )

      result = Fontist::Foundry.verify(output, public_key: public_path)
      expect(result).to be_success
      expect(result.signature_verified).to be true
      expect(result.checksums_verified).to be true
      expect(result.file_status.values).to all(be true)
      expect(result.errors).to be_empty
    end

    it "verifies the committed sample package with its public key" do
      result = Fontist::Foundry.verify(
        File.join(sample_source, "dist"),
        public_key: File.join(sample_source, "public_key.pem"),
      )

      expect(result).to be_success
      expect(result.manifest.version).to eq("1.0.0")
      expect(result.manifest.formula_keys)
        .to contain_exactly("acme_display", "acme_text")
    end

    it "rejects a proprietary formula without license terms" do
      source = File.join(work_dir, "no-terms")
      write_source_without_terms(source)

      expect { build_package(File.join(work_dir, "dist"), source: source) }
        .to raise_error(Fontist::Foundry::Error,
                        /requires a license agreement/)
    end

    it "rejects a declared license terms file that does not exist" do
      source = File.join(work_dir, "missing-terms")
      FileUtils.mkdir_p(File.join(source, "formulas"))
      File.write(File.join(source, "formulas", "acme_display.yml"),
                 sample_formula("acme_display.yml"))
      File.write(
        File.join(source, "foundry.yaml"),
        foundry_yaml(
          formulas: [["acme_display", "formulas/acme_display.yml",
                      "terms/missing.txt", nil]],
        ),
      )

      expect { build_package(File.join(work_dir, "dist"), source: source) }
        .to raise_error(Fontist::Foundry::Error,
                        /License terms file not found/)
    end

    it "rejects an undeclared formula file in the source directory" do
      source = copy_sample_source(File.join(work_dir, "source"))
      FileUtils.cp(File.join(source, "formulas", "acme_text.yml"),
                   File.join(source, "formulas", "extra.yml"))

      expect { build_package(File.join(work_dir, "dist"), source: source) }
        .to raise_error(
          Fontist::Foundry::Error,
          /Formula file not declared in foundry.yaml: formulas\/extra.yml/,
        )
    end

    it "refuses to build into a non-empty output directory" do
      output = File.join(work_dir, "existing")
      FileUtils.mkdir_p(output)
      File.write(File.join(output, "keep.txt"), "existing content")

      expect { build_package(output) }
        .to raise_error(Fontist::Foundry::Error,
                        /Output directory is not empty/)
      expect(File.read(File.join(output, "keep.txt"))).to eq("existing content")
    end

    def write_source_without_terms(dir)
      FileUtils.mkdir_p(File.join(dir, "formulas"))
      File.write(File.join(dir, "formulas", "acme_display.yml"),
                 sample_formula("acme_display.yml"))
      File.write(
        File.join(dir, "foundry.yaml"),
        foundry_yaml(
          formulas: [["acme_display", "formulas/acme_display.yml", nil, nil]],
        ),
      )
      dir
    end
  end

  describe Fontist::Foundry::Verifier do
    let(:dist) { File.join(work_dir, "dist") }

    before { build_package(dist) }

    it "rejects a tampered package file" do
      evil = File.join(work_dir, "evil")
      FileUtils.cp_r(dist, evil)
      File.write(File.join(evil, "LICENSE-NOTICE"), "x")

      result = described_class.new(evil, public_key: public_path).call
      expect(result).not_to be_success
      expect(result.errors.join("\n"))
        .to include("Unexpected file in package: LICENSE-NOTICE")
      expect { result.verify! }
        .to raise_error(Fontist::Foundry::VerificationError)
    end

    it "rejects a tampered formula file, manifest and wrong public key" do
      formula_path = File.join(dist, "formulas", "acme_display.yml")
      File.open(formula_path, "a") { |f| f.write("\n# tampered\n") }
      result = described_class.new(dist, public_key: public_path).call
      expect(result.errors.join("\n"))
        .to match(/Checksum mismatch for formulas\/acme_display.yml/)
      expect(result.file_status["formulas/acme_display.yml"]).to be false

      manifest_path = File.join(dist, "manifest.yaml")
      original = File.read(manifest_path)
      File.write(manifest_path,
                 original.sub("version: 1.0.0", "version: 9.9.9"))
      tampered_manifest = described_class.new(dist,
                                              public_key: public_path).call
      expect(tampered_manifest.errors.join("\n"))
        .to include("Manifest signature verification failed")

      other = Fontist::Foundry::Signer.generate(algorithm: "ed25519")
      wrong_key = described_class.new(dist,
                                      public_key: other.public_key_pem).call
      expect(wrong_key.errors.join("\n"))
        .to include("Manifest signature verification failed")
      expect(wrong_key.signature_verified).to be false
    end

    it "rejects a missing license terms file" do
      evil = File.join(work_dir, "evil")
      FileUtils.cp_r(dist, evil)
      File.delete(File.join(evil, "licenses", "acme_display.txt"))

      result = described_class.new(evil, public_key: public_path).call
      expect(result.errors.join("\n"))
        .to include("Missing package file: licenses/acme_display.txt")
      expect(result.checksums_verified).to be false
    end

    it "reports checksum errors for a missing SHA256SUMS file" do
      evil = File.join(work_dir, "evil")
      FileUtils.cp_r(dist, evil)
      File.delete(File.join(evil, "SHA256SUMS"))

      result = described_class.new(evil, public_key: public_path).call
      expect(result.errors).to include("Checksum file not found: SHA256SUMS")
      expect(result.checksums_verified).to be false
    end
  end

  describe "publish, setup, update and audit" do
    let(:dist) { File.join(work_dir, "dist") }
    let(:bare_repo) { create_bare_repo(File.join(work_dir, "dist.git")) }

    def publish(repo, source: sample_source, package_dir: dist)
      build_package(package_dir, source: source)
      Fontist::Foundry::Publisher.new(
        package_dir,
        repo: repo,
        public_key: public_path,
        branch: "main",
      ).call
    end

    it "publishes a package idempotently and rejects an unverified package" do
      build_package(dist)
      first = Fontist::Foundry::Publisher.new(
        dist, repo: bare_repo, public_key: public_path, branch: "main"
      ).call
      expect(first.changed).to be true
      expect(first.branch).to eq("main")
      expect(first.commit).to match(/\A[0-9a-f]{40}\z/)

      second = Fontist::Foundry::Publisher.new(
        dist, repo: bare_repo, public_key: public_path, branch: "main"
      ).call
      expect(second.changed).to be false
      expect(second.commit).to eq(first.commit)

      other = Fontist::Foundry::Signer.generate(algorithm: "ed25519")
      refs_before = git("for-each-ref", chdir: bare_repo)
      expect do
        Fontist::Foundry::Publisher.new(
          dist, repo: bare_repo, public_key: other.public_key_pem,
                branch: "main"
        ).call
      end.to raise_error(Fontist::Foundry::VerificationError,
                         /signature/)
      expect(git("for-each-ref", chdir: bare_repo)).to eq(refs_before)
    end

    it "sets up a foundry, registers formulas, audits and detects tampering" do
      publish(bare_repo)

      setup = Fontist::Foundry::Installer.new.setup(
        "acme", bare_repo, public_key: public_path
      )
      expect(setup).to be_success
      expect(setup.manifest.version).to eq("1.0.0")

      repo_dir = Fontist::Foundry.repo_path("acme")
      expect(Dir.exist?(repo_dir)).to be true
      expect(Fontist::Formula.find("Acme Display")).not_to be_nil
      expect(Fontist::Formula.find("Acme Text")).not_to be_nil

      record = Fontist::Foundry::TrustStore.new.load("acme")
      expect(record.version).to eq("1.0.0")
      expect(record.manifest_sha256)
        .to eq(Digest::SHA256.file(File.join(repo_dir,
                                             "manifest.yaml")).hexdigest)
      expect(record.public_key_pem).to eq(keys.public_key_pem)
      expect(record.public_key_fingerprint).to eq(keys.key_id)
      expect(record.formulas).to contain_exactly("acme_display", "acme_text")
      expect(record.license_terms).to contain_exactly(
        "licenses/acme_display.txt", "licenses/acme_text.txt"
      )
      expect(record.attribution_file).to eq("ATTRIBUTION.md")
      expect(record.token_env).to be_nil

      report = described_class.audit("acme")
      expect(report).to be_verified
      foundry = report.foundries.first
      expect(foundry.name).to eq("acme")
      expect(foundry.signature_verified).to be true
      expect(foundry.checksums_verified).to be true
      expect(foundry.manifest_matches_trust).to be true
      expect(foundry.files.map(&:verified)).to all(be true)
      expect(foundry.formulas.map(&:key))
        .to contain_exactly("acme_display", "acme_text")
      display = foundry.formulas.find { |f| f.key == "acme_display" }
      expect(display.license_type).to eq("proprietary")
      expect(display.license_terms_delivered).to be true
      expect(display.attribution).to include("Acme Type Foundry")
      expect(display.installed).to be false

      installed_file = Fontist.fonts_path.join(
        "private", "acme", "formulas", "acme_display",
        "AcmeDisplay-Regular.ttf"
      )
      FileUtils.mkdir_p(installed_file.dirname)
      File.write(installed_file, "font bytes")
      installed_report = described_class.audit("acme")
      installed_formula = installed_report.foundries.first.formulas
        .find { |f| f.key == "acme_display" }
      expect(installed_formula.installed).to be true
      expect(installed_formula.installed_files).to eq([installed_file.to_s])

      File.open(File.join(repo_dir, "formulas", "acme_display.yml"), "a") do |f|
        f.write("\n# tampered\n")
      end
      tampered = described_class.audit("acme")
      expect(tampered).not_to be_verified
      tampered_foundry = tampered.foundries.first
      expect(tampered_foundry.checksums_verified).to be false
      expect(tampered_foundry.errors.join("\n")).to include("Checksum mismatch")
      expect(tampered_foundry.formulas.find { |f| f.key == "acme_display" }
        .formula_verified).to be false

      audit_path = File.join(work_dir, "audit.json")
      status = Fontist::CLI.start(
        ["foundry", "audit", "acme", "--format", "json",
         "--output", audit_path],
        exit_on_failure: false,
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
      json = Fontist::JSON.parse(File.read(audit_path))
      expect(json["verified"]).to be false
      expect(json["foundries"].first["name"]).to eq("acme")
    end

    it "rejects setup with the wrong public key or a missing token env" do
      build_package(dist)
      Fontist::Foundry::Publisher.new(
        dist, repo: bare_repo, public_key: public_path, branch: "main"
      ).call
      other = Fontist::Foundry::Signer.generate(algorithm: "ed25519")

      expect do
        Fontist::Foundry::Installer.new.setup(
          "acme", bare_repo, public_key: other.public_key_pem
        )
      end.to raise_error(Fontist::Foundry::VerificationError, /signature/)
      expect(Fontist::Foundry::TrustStore.new.exists?("acme")).to be false
      expect(Dir.exist?(Fontist::Foundry.repo_path("acme"))).to be false

      expect do
        Fontist::Foundry::Installer.new.setup(
          "acme", bare_repo, public_key: public_path,
                             token_env: "FONTIST_TEST_MISSING_TOKEN"
        )
      end.to raise_error(Fontist::Foundry::Error,
                         /Token environment variable/)
    end

    it "resolves tokens from the environment without storing them" do
      ENV["FONTIST_TEST_FOUNDRY_TOKEN"] = "secret-token"
      expect(Fontist::Foundry::Git.resolve_token("FONTIST_TEST_FOUNDRY_TOKEN"))
        .to eq(["secret-token", "FONTIST_TEST_FOUNDRY_TOKEN"])

      env = Fontist::Foundry::Git.config_env("secret-token", "x-access-token")
      expect(env.values).to include("http.extraHeader")
      expect(env.values).to include(
        "AUTHORIZATION: basic #{['x-access-token:secret-token'].pack('m0')}",
      )
      ENV.delete("FONTIST_TEST_FOUNDRY_TOKEN")
      expect do
        Fontist::Foundry::Git.resolve_token("FONTIST_TEST_FOUNDRY_TOKEN")
      end.to raise_error(Fontist::Foundry::Error,
                         /Token environment variable/)
    end

    it "updates a foundry and removes files dropped from the new manifest" do
      publish(bare_repo)
      Fontist::Foundry::Installer.new.setup(
        "acme", bare_repo, public_key: public_path
      )

      v2_source = minimal_source(File.join(work_dir, "source-v2"),
                                 version: "2.0.0")
      v2_dist = File.join(work_dir, "dist-v2")
      publish(bare_repo, source: v2_source, package_dir: v2_dist)

      result = Fontist::Foundry::Installer.new.update("acme")
      expect(result).to be_success
      expect(result.manifest.version).to eq("2.0.0")

      record = Fontist::Foundry::TrustStore.new.load("acme")
      expect(record.version).to eq("2.0.0")
      expect(record.formulas).to eq(["acme_display"])
      expect(record.license_terms).to eq(["licenses/acme_display.txt"])

      repo_dir = Fontist::Foundry.repo_path("acme")
      expect(File).not_to exist(File.join(repo_dir, "formulas",
                                          "acme_text.yml"))
      expect(File).not_to exist(File.join(repo_dir, "licenses",
                                          "acme_text.txt"))
      expect(Fontist::Formula.find("Acme Display")).not_to be_nil
      expect(Fontist::Formula.find("Acme Text")).to be_nil
      expect(described_class.audit("acme")).to be_verified

      Fontist::Foundry::Installer.new.remove("acme")
      expect(Dir.exist?(repo_dir)).to be false
      expect(Fontist::Foundry::TrustStore.new.exists?("acme")).to be false
    end
  end

  describe "CLI and CI template" do
    it "renders a valid GitHub Actions publish workflow" do
      content = Fontist::Foundry::CliTemplate.render
      workflow = YAML.safe_load(content)
      expect(workflow["name"]).to eq("Publish foundry package")
      steps = workflow.dig("jobs", "publish", "steps")
      commands = steps.filter_map { |step| step["run"] }.join("\n")
      expect(commands).to include("fontist foundry build .")
      expect(commands).to include("fontist foundry verify dist")
      expect(commands).to include("fontist foundry publish dist")
      expect(content).to include("secrets.FOUNDRY_SIGNING_KEY")
      expect(content).to include("vars.FOUNDRY_DIST_REPOSITORY")
      expect(content).not_to include("Co-authored-by")
    end

    it "runs keygen, build, verify, publish, setup, audit and update" do
      keys_dir = File.join(work_dir, "keys")
      expect(Fontist::CLI.start(
               ["foundry", "keygen", "--output", keys_dir],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      signing_key = File.join(keys_dir, "foundry-signing-key.pem")
      public_key = File.join(keys_dir, "foundry-public-key.pem")
      expect(File).to exist(signing_key)
      expect(File).to exist(public_key)
      unless Gem.win_platform?
        expect(File.stat(signing_key).mode & 0o777).to eq(0o600)
      end
      expect(Fontist::CLI.start(
               ["foundry", "keygen", "--output", keys_dir],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)

      dist = File.join(work_dir, "cli-dist")
      expect(Fontist::CLI.start(
               ["foundry", "build", sample_source,
                "--signing-key", signing_key, "--output", dist],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(Fontist::CLI.start(
               ["foundry", "verify", dist, "--public-key", public_key],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)

      bare_repo = create_bare_repo(File.join(work_dir, "cli-dist.git"))
      expect(Fontist::CLI.start(
               ["foundry", "publish", dist, "--repo", bare_repo,
                "--branch", "main", "--public-key", public_key],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(Fontist::CLI.start(
               ["foundry", "setup", "acme", bare_repo,
                "--public-key", public_key],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)

      audit_path = File.join(work_dir, "cli-audit.json")
      expect(Fontist::CLI.start(
               ["foundry", "audit", "acme", "--format", "json",
                "--output", audit_path],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      report = Fontist::JSON.parse(File.read(audit_path))
      expect(report["verified"]).to be true
      expect(report["foundries"].first["name"]).to eq("acme")

      expect(Fontist::CLI.start(
               ["foundry", "update", "acme"],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)

      template_path = File.join(work_dir, "publish-foundry.yml")
      expect(Fontist::CLI.start(
               ["foundry", "ci-template", "--output", template_path],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(YAML.safe_load_file(template_path)["jobs"]["publish"])
        .not_to be_nil
      expect(Fontist::CLI.start(
               ["foundry", "ci-template", "--output", template_path],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)

      expect(Fontist::CLI.start(
               ["foundry", "remove", "acme"],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_SUCCESS)
      expect(Fontist::CLI.start(
               ["foundry", "audit", "acme"],
               exit_on_failure: false,
             )).to eq(Fontist::CLI::STATUS_REPO_NOT_FOUND)
    end
  end
end
