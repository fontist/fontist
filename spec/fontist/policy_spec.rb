require "spec_helper"
require "rexml/document"

RSpec.describe Fontist::Policy do
  def write_policy(dir, yaml, name: "policy.yml")
    path = File.join(dir, name)
    File.write(path, yaml)
    path
  end

  def evaluate(policy_path, fonts)
    policy = described_class.from_file(policy_path)
    lockfile = Fontist::Lockfile.build(fonts)
    policy.evaluate(lockfile)
  end

  def malformed_rule(field, value)
    header = "schema_version: 1\nname: x\nrules:\n  - id: r\n"
    "#{header}    action: allow\n    #{field}: #{value}\n"
  end

  it "loads the fixture policy" do
    with_compliance_sandbox do
      policy = described_class.from_file(compliance_policy_path)
      expect(policy.schema_version).to eq(1)
      expect(policy.name).to eq("Open Fonts Policy")
      expect(policy.default_action).to eq("deny")
      expect(policy.rules.map(&:id))
        .to eq(%w[deny-restricted-embedding allow-open-no-rfn])
      expect(policy.rules.last.license_category).to eq(["open"])
      expect(policy.rules.last.rfn).to eq(["no-rfn"])
      expect(policy.rules.last.sources_allowlist).to eq(%w[google archive])
    end
  end

  it "loads JSON policies as well as YAML" do
    with_compliance_sandbox do |dir|
      json = Fontist::JSON.dump({
                                  "schema_version" => 1,
                                  "name" => "JSON policy",
                                  "default" => "allow",
                                  "rules" => [],
                                })
      path = write_policy(dir, json, name: "policy.json")
      policy = described_class.from_file(path)
      expect(policy.name).to eq("JSON policy")
      expect(policy.default_action).to eq("allow")
    end
  end

  it "allows compliant fonts and denies restricted embedding or default" do
    with_compliance_sandbox do
      allowed = evaluate(compliance_policy_path, ["Acme Script"])
      expect(allowed.allowed?).to be true
      expect(allowed.denied_results).to be_empty
      expect(allowed.results.map(&:rule_id).uniq)
        .to eq(["allow-open-no-rfn"])

      serif = evaluate(compliance_policy_path, ["Acme Serif"])
      expect(serif.denied?).to be true
      expect(serif.results.size).to eq(2)
      bold = serif.results.find { |result| result.target.style_type == "Bold" }
      regular = serif.results.find do |result|
        result.target.style_type == "Regular"
      end
      expect(bold.rule_id).to eq("deny-restricted-embedding")
      expect(bold.action).to eq("deny")
      expect(regular.rule_id).to be_nil
      expect(regular.action).to eq("deny")
      expect(regular.message_text).to include("fs_type=0x0000")
      expect(bold.message_text).to include("embedding=no-subsetting")

      proprietary = evaluate(compliance_policy_path, ["Proprietary Sans"])
      expect(proprietary.denied?).to be true
      result = proprietary.results.first
      expect(result.rule_id).to eq("deny-restricted-embedding")
      expect(result.target.fs_type).to eq(0x0102)
      expect(result.target.embedding)
        .to eq(%w[restricted-license no-subsetting])
      expect(result.message_text).to include("license_category=proprietary")
    end
  end

  it "enforces source allowlists strictly while any-source rules match" do
    with_compliance_sandbox do |dir|
      allowlist_policy = write_policy(dir, <<~YAML)
        schema_version: 1
        name: Google only
        default: deny
        rules:
          - id: allow-google-open
            action: allow
            license_category: open
            rfn: no-rfn
            sources_allowlist: google
      YAML
      denied = evaluate(allowlist_policy, ["Acme Script"])
      expect(denied.denied?).to be true
      expect(denied.results.map(&:rule_id).uniq).to eq([nil])

      any_source_policy = write_policy(dir, <<~YAML, name: "any.yml")
        schema_version: 1
        name: Any trusted source
        default: deny
        rules:
          - id: allow-trusted-open
            action: allow
            license_category: open
            rfn: no-rfn
            source: google
      YAML
      allowed = evaluate(any_source_policy, ["Acme Script"])
      expect(allowed.allowed?).to be true
      expect(allowed.results.map(&:rule_id).uniq).to eq(["allow-trusted-open"])
    end
  end

  it "matches RFN, license category and first-match ordering" do
    with_compliance_sandbox do |dir|
      rfn_policy = write_policy(dir, <<~YAML)
        schema_version: 1
        name: RFN
        default: deny
        rules:
          - id: allow-open-rfn
            action: allow
            license_category: open
            rfn: rfn
      YAML
      result = evaluate(rfn_policy, ["Acme Serif"])
      expect(result.allowed?).to be true
      expect(result.results.map(&:rule_id).uniq).to eq(["allow-open-rfn"])

      first_match = write_policy(dir, <<~YAML, name: "order.yml")
        schema_version: 1
        name: Order
        default: deny
        rules:
          - id: allow-open
            action: allow
            license_category: open
          - id: deny-subsetting
            action: deny
            embedding: no-subsetting
      YAML
      ordered = evaluate(first_match, ["Acme Serif"])
      expect(ordered.allowed?).to be true
      expect(ordered.results.map(&:rule_id).uniq).to eq(["allow-open"])

      reversed = write_policy(dir, <<~YAML, name: "reverse.yml")
        schema_version: 1
        name: Reverse
        default: deny
        rules:
          - id: deny-subsetting
            action: deny
            embedding: no-subsetting
          - id: allow-open
            action: allow
            license_category: open
      YAML
      denied = evaluate(reversed, ["Acme Serif"])
      expect(denied.denied?).to be true
      bold = denied.results.find { |r| r.target.style_type == "Bold" }
      regular = denied.results.find { |r| r.target.style_type == "Regular" }
      expect(bold.rule_id).to eq("deny-subsetting")
      expect(regular.rule_id).to eq("allow-open")
    end
  end

  it "matches fsType bits, exact fsType values and formula/font globs" do
    with_compliance_sandbox do |dir|
      bits_policy = write_policy(dir, <<~YAML)
        schema_version: 1
        name: fsType bits
        default: allow
        rules:
          - id: deny-restricted
            action: deny
            fs_type_bits:
              - restricted-license
              - bitmap-only
      YAML
      denied = evaluate(bits_policy, ["Proprietary Sans", "Mystery Display"])
      expect(denied.denied?).to be true
      expect(denied.denied_results.size).to eq(2)
      expect(denied.denied_results.map(&:rule_id).uniq)
        .to eq(["deny-restricted"])

      exact_policy = write_policy(dir, <<~YAML, name: "exact.yml")
        schema_version: 1
        name: Exact fsType
        default: allow
        rules:
          - id: deny-bitmap
            action: deny
            fs_type: "0x0200"
      YAML
      exact = evaluate(exact_policy, ["Mystery Display", "Acme Serif"])
      denied_styles = exact.denied_results.map do |result|
        [result.target.formula_key, result.target.style_type]
      end
      expect(denied_styles).to eq([["mystery_display", "Regular"]])
      expect(exact.denied_results.first.rule_id).to eq("deny-bitmap")

      glob_policy = write_policy(dir, <<~YAML, name: "glob.yml")
        schema_version: 1
        name: Glob
        default: allow
        rules:
          - id: deny-acme-formulas
            action: deny
            formula: acme_*
      YAML
      globbed = evaluate(glob_policy, ["Acme Serif", "Proprietary Sans"])
      expect(globbed.denied_results.map { |r| r.target.formula_key }.uniq)
        .to eq(["acme_serif"])

      font_policy = write_policy(dir, <<~YAML, name: "font.yml")
        schema_version: 1
        name: Font glob
        default: allow
        rules:
          - id: deny-proprietary-sans
            action: deny
            font: Proprietary*
      YAML
      font_glob = evaluate(font_policy, ["Proprietary Sans"])
      expect(font_glob.denied?).to be true
      expect(font_glob.denied_results.first.rule_id)
        .to eq("deny-proprietary-sans")
    end
  end

  it "supports SPDX license selectors in rules" do
    with_compliance_sandbox do |dir|
      policy_path = write_policy(dir, <<~YAML)
        schema_version: 1
        name: SPDX selector
        default: deny
        rules:
          - id: deny-rfn-license
            action: deny
            spdx_license: OFL-1.1-RFN
          - id: allow-ofl-11
            action: allow
            spdx_license: OFL-1.1
      YAML
      result = evaluate(policy_path, ["Acme Serif", "Acme Script"])
      serif = result.results.select { |r| r.target.formula_key == "acme_serif" }
      script = result.results.select do |r|
        r.target.formula_key == "acme_script"
      end
      expect(serif.map(&:rule_id).uniq).to eq(["deny-rfn-license"])
      expect(script.map(&:action).uniq).to eq(["allow"])
    end
  end

  it "validates policy documents and rejects malformed rules" do
    with_compliance_sandbox do |dir|
      malformed = [
        "schema_version: 2\nname: x\n",
        "schema_version: 1\nname: x\ndefault: maybe\n",
        "schema_version: 1\nname: x\nrules:\n  - action: allow\n",
        "schema_version: 1\nname: x\nrules:\n  - id: r\n    action: maybe\n",
        malformed_rule("license_category", "gray"),
        malformed_rule("rfn", "sometimes"),
        malformed_rule("embedding", "unknown-bit"),
        malformed_rule("fs_type_bits", "unknown-bit"),
        "not: [valid: yaml\n",
      ]
      malformed.each_with_index do |content, index|
        path = write_policy(dir, content, name: "bad-#{index}.yml")
        expect { described_class.from_file(path) }
          .to raise_error(Fontist::Errors::InvalidPolicyError)
      end
    end
  end

  it "authorizes or denies installing a formula" do
    with_compliance_sandbox do |dir|
      formula = Fontist::Formula.find_many("Proprietary Sans").first
      deny_policy = described_class.from_file(compliance_policy_path)
      expect do
        deny_policy.authorize_license!(formula, font_name: "Proprietary Sans")
      end.to raise_error(Fontist::Errors::PolicyViolationError) do |error|
        expect(error.evaluation).to be_a(Fontist::Policy::Evaluation)
        expect(error.message).to include("Proprietary Sans")
      end

      allow_path = write_policy(dir, <<~YAML)
        schema_version: 1
        name: Allow proprietary
        default: deny
        rules:
          - id: allow-proprietary
            action: allow
            license_category: proprietary
      YAML
      allow_policy = described_class.from_file(allow_path)
      evaluation = allow_policy.authorize_license!(
        formula, font_name: "Proprietary Sans"
      )
      expect(evaluation.allowed?).to be true
      expect(evaluation.results.first.rule_id).to eq("allow-proprietary")
    end
  end

  it "renders text, SARIF and JUnit reports" do
    with_compliance_sandbox do
      policy = described_class.from_file(compliance_policy_path)
      lockfile = Fontist::Lockfile.build(["Acme Serif"])
      evaluation = policy.evaluate(lockfile)

      text = described_class.render_report(evaluation, format: "text")
      expect(text).to include("Policy: Open Fonts Policy")
      expect(text).to include("Evaluated 2 target(s): 0 allowed, 2 denied")
      expect(text).to include("Result: FAIL")
      expect(text).to include("DENY  acme_serif: Acme Serif [Bold]")

      sarif = parse_json(described_class.render_report(evaluation,
                                                       format: "sarif"))
      expect(sarif["version"]).to eq("2.1.0")
      expect(sarif["$schema"]).to include("sarif")
      run = sarif["runs"].first
      driver = run["tool"]["driver"]
      expect(driver["name"]).to eq("fontist")
      expect(driver["version"]).to eq(Fontist::VERSION)
      expect(driver["rules"].map { |rule| rule["id"] })
        .to include("fontist-policy/deny-restricted-embedding",
                    "fontist-policy/default")
      expect(run["results"].size).to eq(2)
      bold = run["results"].find do |result|
        result["properties"]["fontist"]["style"] == "Bold"
      end
      expect(bold["level"]).to eq("error")
      expect(bold["ruleId"])
        .to eq("fontist-policy/deny-restricted-embedding")
      expect(bold["message"]["text"]).to include("fs_type=0x0100")
      location = bold["locations"].first
      uri = location["physicalLocation"]["artifactLocation"]["uri"]
      expect(uri).to eq("AcmeSerif-Bold.ttf")
      props = bold["properties"]["fontist"]
      expect(props).to include(
        "formula" => "acme_serif",
        "license_category" => "open",
        "spdx_license" => "OFL-1.1-RFN",
        "rfn" => "rfn",
        "fs_type" => "0x0100",
        "embedding" => "no-subsetting",
        "sources" => "google",
        "rule" => "deny-restricted-embedding",
        "action" => "deny",
      )
      expect(run["properties"]["fontist"]).to include(
        "policy" => "Open Fonts Policy",
        "evaluated" => 2,
        "allowed" => 0,
        "denied" => 2,
      )

      junit = REXML::Document.new(
        described_class.render_report(evaluation, format: "junit"),
      ).root
      expect(junit.name).to eq("testsuites")
      expect(junit.attributes["tests"]).to eq("2")
      expect(junit.attributes["failures"]).to eq("2")
      expect(junit.attributes["errors"]).to eq("0")
      suite = junit.elements["testsuite"]
      expect(suite.attributes["name"]).to eq("Open Fonts Policy")
      cases = suite.elements.to_a("testcase")
      expect(cases.size).to eq(2)
      bold_case = cases.find { |c| c.attributes["name"].include?("Bold") }
      failure = bold_case.elements["failure"]
      expect(failure.attributes["message"])
        .to eq("Denied by rule 'deny-restricted-embedding'")
      expect(failure.attributes["type"]).to eq("PolicyViolation")
      expect(failure.text).to include("fs_type=0x0100")

      passing = policy.evaluate(Fontist::Lockfile.build(["Acme Script"]))
      pass_sarif = parse_json(described_class.render_report(passing,
                                                            format: "sarif"))
      expect(pass_sarif["runs"].first["results"]).to eq([])
      pass_junit = REXML::Document.new(
        described_class.render_report(passing, format: "junit"),
      ).root
      expect(pass_junit.attributes["failures"]).to eq("0")
      expect(described_class.render_report(passing, format: "text"))
        .to include("Result: PASS")

      expect { described_class.render_report(evaluation, format: "bogus") }
        .to raise_error(Fontist::Errors::ComplianceError)
    end
  end

  def parse_json(content)
    Fontist::JSON.parse(content)
  end
end
