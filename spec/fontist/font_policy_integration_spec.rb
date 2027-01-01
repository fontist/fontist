require "spec_helper"

RSpec.describe "Font license confirmation policy integration" do
  def write_license_formula
    write_compliance_formula("policy_license_fixture", <<~YAML)
      schema_version: 5
      name: Policy License Fixture
      min_fontist: "999.0.0"
      requires_license_agreement: |-
        Policy License Fixture EULA
        You must accept this license before installing the font.
      resources:
        fixture.zip:
          urls:
          - https://example.org/fixture.zip
      fonts:
      - name: Policy License Fixture
        styles:
        - family_name: Policy License Fixture
          type: Regular
          full_name: Policy License Fixture Regular
          post_script_name: PolicyLicenseFixture-Regular
          font: Fixture-Regular.ttf
          formats:
          - ttf
    YAML
  end

  def write_policy(dir, name, yaml)
    path = File.join(dir, name)
    File.write(path, yaml)
    path
  end

  it "raises PolicyViolationError before license confirmation when denied" do
    with_compliance_sandbox do |dir|
      write_license_formula
      deny_policy = write_policy(dir, "deny.yml", <<~YAML)
        schema_version: 1
        name: Deny proprietary
        default: deny
        rules:
          - id: deny-proprietary
            action: deny
            license_category: proprietary
      YAML

      expect do
        Fontist::Font.install(
          "Policy License Fixture",
          formula: true,
          confirmation: "no",
          policy: deny_policy,
        )
      end.to raise_error(Fontist::Errors::PolicyViolationError) do |error|
        expect(error.message).to include("Policy License Fixture")
        expect(error.evaluation.denied?).to be true
      end
    end
  end

  it "treats a policy allow as non-interactive license acceptance" do
    with_compliance_sandbox do |dir|
      write_license_formula
      allow_policy = write_policy(dir, "allow.yml", <<~YAML)
        schema_version: 1
        name: Allow proprietary
        default: deny
        rules:
          - id: allow-proprietary
            action: allow
            license_category: proprietary
      YAML

      # Without a policy the existing license confirmation rejects the install.
      expect do
        Fontist::Font.install(
          "Policy License Fixture",
          formula: true,
          confirmation: "no",
        )
      end.to raise_error(Fontist::Errors::LicensingError)

      # With an allow policy, license confirmation passes and the installer
      # reaches its min_fontist check without any interactive prompt.
      expect do
        Fontist::Font.install(
          "Policy License Fixture",
          formula: true,
          confirmation: "no",
          policy: allow_policy,
        )
      end.to raise_error(Fontist::Errors::FontistVersionError)
    end
  end

  it "honours FONTIST_POLICY for installs" do
    with_compliance_sandbox do |dir|
      write_license_formula
      policy_path = write_policy(dir, "env.yml", <<~YAML)
        schema_version: 1
        name: Deny all
        default: deny
        rules: []
      YAML
      ENV["FONTIST_POLICY"] = policy_path

      expect do
        Fontist::Font.install(
          "Policy License Fixture",
          formula: true,
          confirmation: "no",
        )
      end.to raise_error(Fontist::Errors::PolicyViolationError)
    ensure
      ENV.delete("FONTIST_POLICY")
    end
  end
end
