require "spec_helper"
require "rexml/document"

RSpec.describe "fontist compliance CLI" do
  it "writes, verifies and re-verifies a deterministic lockfile" do
    with_compliance_sandbox do |dir|
      first = File.join(dir, "first.lock.json")
      second = File.join(dir, "second.lock.json")
      status, _out, _err = run_fontist_cli(
        "lock", "write", "Acme Script", "--output", first
      )
      expect(status).to eq(0)
      expect(Fontist::Lockfile.from_file(first).formulas.first.key)
        .to eq("acme_script")

      run_fontist_cli("lock", "write", "Acme Script", "--output", second)
      expect(File.read(first)).to eq(File.read(second))

      status, _out, _err = run_fontist_cli("lock", "verify", first)
      expect(status).to eq(0)

      rewrite_compliance_formula("acme_script") do |yaml|
        yaml.sub("spdx_license: OFL-1.1-no-RFN",
                 "spdx_license: OFL-1.1-RFN")
      end
      status, _out, _err = run_fontist_cli("lock", "verify", first)
      expect(status).to eq(Fontist::CLI::STATUS_LOCKFILE_MISMATCH)

      status, _out, _err = run_fontist_cli("lock", "verify",
                                           File.join(dir, "missing.json"))
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
    end
  end

  it "writes SBOMs to stdout and files, and from a lockfile" do
    with_compliance_sandbox do |dir|
      status, out, err = run_fontist_cli(
        "sbom", "write", "Acme Serif", "--format", "cyclonedx-json"
      )
      expect([status, err]).to eq([0, ""])
      doc = Fontist::JSON.parse(out)
      expect(doc["bomFormat"]).to eq("CycloneDX")
      expect(doc["specVersion"]).to eq("1.7")

      cdx_path = File.join(dir, "fonts.cdx.xml")
      status, _out, _err = run_fontist_cli(
        "sbom", "write", "Acme Serif", "--format", "cyclonedx-xml",
        "--output", cdx_path
      )
      expect(status).to eq(0)
      expect(File.read(cdx_path)).to include("<bom")

      lock_path = File.join(dir, "fontist.lock.json")
      run_fontist_cli("lock", "write", "Acme Serif", "--output", lock_path)
      spdx_path = File.join(dir, "fonts.spdx.json")
      status, _out, _err = run_fontist_cli(
        "sbom", "write", "--lockfile", lock_path, "--format", "spdx-json",
        "--output", spdx_path
      )
      expect(status).to eq(0)
      expect(Fontist::JSON.parse(File.read(spdx_path))["@context"])
        .to include("3.0.1")

      status, _out, _err = run_fontist_cli(
        "sbom", "write", "Acme Serif", "--format", "bogus"
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
    end
  end

  it "checks policies with text, SARIF and JUnit reports" do
    with_compliance_sandbox do |dir|
      policy = compliance_policy_path

      status, out, err = run_fontist_cli(
        "policy", "check", "Acme Script", "--policy", policy
      )
      expect([status, err]).to eq([0, ""])
      expect(out).to include("Policy: Open Fonts Policy")
      expect(out).to include("Result: PASS")

      sarif_path = File.join(dir, "policy.sarif")
      status, _out, _err = run_fontist_cli(
        "policy", "check", "Proprietary Sans", "--policy", policy,
        "--report", "sarif", "--output", sarif_path
      )
      expect(status).to eq(Fontist::CLI::STATUS_POLICY_VIOLATION)
      sarif = Fontist::JSON.parse(File.read(sarif_path))
      expect(sarif["version"]).to eq("2.1.0")
      expect(sarif["runs"].first["results"].first["ruleId"])
        .to eq("fontist-policy/deny-restricted-embedding")

      junit_path = File.join(dir, "policy.xml")
      status, _out, _err = run_fontist_cli(
        "policy", "check", "Acme Serif", "--policy", policy,
        "--report", "junit", "--output", junit_path
      )
      expect(status).to eq(Fontist::CLI::STATUS_POLICY_VIOLATION)
      junit = REXML::Document.new(File.read(junit_path)).root
      expect(junit.attributes["tests"]).to eq("2")
      expect(junit.attributes["failures"]).to eq("2")

      lock_path = File.join(dir, "fontist.lock.json")
      run_fontist_cli("lock", "write", "Acme Script", "--output", lock_path)
      status, out, err = run_fontist_cli(
        "policy", "check", "--lockfile", lock_path, "--policy", policy
      )
      expect([status, err]).to eq([0, ""])
      expect(out).to include("Result: PASS")

      status, _out, _err = run_fontist_cli("policy", "check", "Acme Script")
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)

      bad_policy = File.join(dir, "bad.yml")
      File.write(bad_policy,
                 "schema_version: 1\nrules:\n  - id: x\n    action: nope\n")
      status, _out, _err = run_fontist_cli(
        "policy", "check", "Acme Script", "--policy", bad_policy
      )
      expect(status).to eq(Fontist::CLI::STATUS_UNKNOWN_ERROR)
    end
  end

  it "uses FONTIST_POLICY when --policy is not given" do
    with_compliance_sandbox do
      ENV["FONTIST_POLICY"] = compliance_policy_path.to_s
      status, out, err = run_fontist_cli("policy", "check", "Acme Script")
      expect([status, err]).to eq([0, ""])
      expect(out).to include("Result: PASS")
    ensure
      ENV.delete("FONTIST_POLICY")
    end
  end

  it "generates NOTICE and OFL attribution files via policy notice" do
    with_compliance_sandbox do |dir|
      status, out, err = run_fontist_cli(
        "policy", "notice", "Acme Script"
      )
      expect([status, err]).to eq([0, ""])
      expect(out).to start_with("FONTIST NOTICE")

      notice_path = File.join(dir, "NOTICE")
      ofl_path = File.join(dir, "OFL.txt")
      ofl_dir = File.join(dir, "OFL")
      status, _out, _err = run_fontist_cli(
        "policy", "notice", "Acme Script",
        "--output", notice_path, "--ofl", ofl_path, "--ofl-dir", ofl_dir
      )
      expect(status).to eq(0)
      expect(File.read(notice_path)).to include("Acme Script (acme_script)")
      expect(File.read(ofl_path))
        .to include("SIL OPEN FONT LICENSE ATTRIBUTION")
      expect(Dir.children(ofl_dir)).to eq(["OFL-acme_script.txt"])

      lock_path = File.join(dir, "fontist.lock.json")
      run_fontist_cli("lock", "write", "Acme Script", "--output", lock_path)
      status, out, err = run_fontist_cli(
        "policy", "notice", "--lockfile", lock_path
      )
      expect([status, err]).to eq([0, ""])
      expect(out).to include("Acme Script (acme_script)")
    end
  end

  it "enforces --policy during fontist install" do
    with_compliance_sandbox do |dir|
      status, _out, _err = run_fontist_cli(
        "install", "--formula", "--policy", compliance_policy_path.to_s,
        "Proprietary Sans"
      )
      expect(status).to eq(Fontist::CLI::STATUS_POLICY_VIOLATION)

      allow_path = File.join(dir, "allow.yml")
      File.write(allow_path, <<~YAML)
        schema_version: 1
        name: Allow proprietary
        default: deny
        rules:
          - id: allow-proprietary
            action: allow
            license_category: proprietary
      YAML
      license_fixture = Fontist.formulas_path.join("policy_license_fixture.yml")
      File.write(license_fixture, <<~YAML)
        schema_version: 5
        name: Policy License Fixture
        min_fontist: "999.0.0"
        requires_license_agreement: |-
          Policy License Fixture EULA
        resources:
          fixture.zip:
            urls:
            - https://example.org/fixture.zip
        fonts:
        - name: Policy License Fixture
          styles:
          - family_name: Policy License Fixture
            type: Regular
            font: Fixture-Regular.ttf
            formats:
            - ttf
      YAML
      Fontist::FromFileCache.clear
      Fontist::Index.rebuild
      status, _out, _err = run_fontist_cli(
        "install", "--formula", "--policy", allow_path,
        "Policy License Fixture"
      )
      expect(status).to eq(Fontist::CLI::STATUS_FONTIST_VERSION_ERROR)
    end
  end
end
