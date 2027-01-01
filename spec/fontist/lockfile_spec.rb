require "spec_helper"
require "digest"

COMPLIANCE_ACME_SERIF_SHA = "b8f3a4a7c9f190e0bf0f4682e6d18146" \
                            "e6d34c07533b90a32a19b208766cbb9f".freeze
COMPLIANCE_ACME_SCRIPT_SHA1 = "7b25ae2cc28a205edfdfee684d985693" \
                              "6705188058d34423ddb59bb6152d6a6a".freeze
COMPLIANCE_ACME_SCRIPT_SHA2 = "b819b6b47ee4dbf66d34747d2f98515e" \
                              "87dfdb56fd98436fb2d90405353945e8".freeze

RSpec.describe Fontist::Lockfile do
  it "records formula metadata, resources, styles, fsType and RFN" do
    with_compliance_sandbox do
      lockfile = described_class.build(["Acme Serif"])

      expect(lockfile.schema_version).to eq(1)
      formula = lockfile.formulas.first
      expect(formula.key).to eq("acme_serif")
      expect(formula.name).to eq("Acme Serif")
      expect(formula.license_category).to eq("open")
      expect(formula.spdx_license).to eq("OFL-1.1-RFN")
      expect(formula.rfn).to eq("rfn")
      expect(formula.sources).to eq(["google"])
      expect(formula.license_text).to include("SIL Open Font License")

      resource = formula.resources.first
      expect(resource.name).to eq("acme_serif_ttf")
      expect(resource.source).to eq("google")
      expect(resource.urls).to eq([
                                    "https://fonts.example.org/acme-serif/AcmeSerif-Regular.ttf",
                                    "https://mirror.example.org/acme-serif/AcmeSerif-Regular.ttf",
                                  ])
      expect(resource.sha256)
        .to eq(COMPLIANCE_ACME_SERIF_SHA)
      expect(resource.file_size).to eq(12_345)
      expect(resource.format).to eq("ttf")
      expect(resource.files).to eq(["AcmeSerif-Regular.ttf",
                                    "AcmeSerif-Bold.ttf"])

      font = formula.fonts.first
      expect(font.name).to eq("Acme Serif")
      expect(font.styles.map(&:type)).to eq(["Bold", "Regular"])
      bold = font.styles.find { |style| style.type == "Bold" }
      regular = font.styles.find { |style| style.type == "Regular" }
      expect(bold.fs_type).to eq(0x0100)
      expect(bold.embedding).to eq(["no-subsetting"])
      expect(bold.font).to eq("AcmeSerif-Bold.ttf")
      expect(bold.formats).to eq(["ttf"])
      expect(bold.variable_font).to be false
      expect(regular.fs_type).to eq(0)
      expect(regular.embedding).to eq([])
      expect(regular.font).to eq("AcmeSerif-Regular.ttf")
    end
  end

  it "preserves multiple resource checksums and per-style resources" do
    with_compliance_sandbox do
      lockfile = described_class.build(["acme_script"])
      formula = lockfile.formulas.first

      expect(formula.license_category).to eq("open")
      expect(formula.spdx_license).to eq("OFL-1.1-no-RFN")
      expect(formula.rfn).to eq("no-rfn")
      expect(formula.sources).to eq(["archive", "google"])
      expect(formula.resources.map(&:name))
        .to eq(["acme_script_archive", "acme_script_google"])

      archive = formula.resources.find { |r| r.name == "acme_script_archive" }
      expect(archive.sha256).to eq([COMPLIANCE_ACME_SCRIPT_SHA1,
                                    COMPLIANCE_ACME_SCRIPT_SHA2])

      italic = formula.fonts.first.styles.find do |style|
        style.type == "Italic"
      end
      expect(italic.fs_type).to eq(0x0004)
      expect(italic.embedding).to eq(["preview-print"])
      expect(italic.source_resource).to eq("acme_script_archive")
      regular = formula.fonts.first.styles.find do |style|
        style.type == "Regular"
      end
      expect(regular.source_resource).to eq("acme_script_google")
      expect(regular.fs_type).to eq(0)
    end
  end

  it "records proprietary and unknown licenses with embedding bits" do
    with_compliance_sandbox do
      lockfile = described_class.build(["Proprietary Sans", "Mystery Display"])
      proprietary = lockfile.formulas.find { |f| f.key == "proprietary_sans" }
      mystery = lockfile.formulas.find { |f| f.key == "mystery_display" }

      expect(proprietary.license_category).to eq("proprietary")
      expect(proprietary.spdx_license).to be_nil
      expect(proprietary.rfn).to eq("unspecified")
      expect(proprietary.sources).to eq(["apple_cdn"])
      expect(proprietary.license_text).to include("Proprietary Sans EULA")
      style = proprietary.fonts.first.styles.first
      expect(style.fs_type).to eq(0x0102)
      expect(style.embedding).to eq(%w[restricted-license no-subsetting])

      expect(mystery.license_category).to eq("unknown")
      expect(mystery.rfn).to eq("unspecified")
      expect(mystery.sources).to eq(["windows_fod"])
      expect(mystery.fonts.first.styles.first.fs_type).to eq(0x0200)
      expect(mystery.fonts.first.styles.first.embedding).to eq(["bitmap-only"])
    end
  end

  it "serializes reproducibly, without timestamps or machine paths" do
    with_compliance_sandbox do |dir|
      first = described_class.build(["Acme Serif", "Acme Script"])
      second = described_class.build(["Acme Script", "Acme Serif"])
      json = described_class.serialize(first)
      expect(described_class.serialize(second)).to eq(json)
      parsed = Fontist::JSON.parse(json)
      expect(parsed.keys).to eq(%w[schema_version formulas])
      expect(json).not_to include("timestamp")
      expect(json).not_to include(dir)

      output = File.join(dir, "fontist.lock.json")
      described_class.write(["Acme Script", "Acme Serif"], output)
      expect(File.read(output)).to eq(json)
    end
  end

  it "round-trips through JSON and YAML lockfiles" do
    with_compliance_sandbox do |dir|
      lockfile = described_class.build(["Acme Serif"])
      json = described_class.serialize(lockfile, format: :json)

      from_json = described_class.from_json(json)
      expect(from_json.schema_version).to eq(1)
      expect(from_json.formulas.first.key).to eq("acme_serif")
      expect(from_json.formulas.first.fonts.first.styles.map(&:fs_type))
        .to eq([0x0100, 0])

      json_path = File.join(dir, "fontist.lock.json")
      File.write(json_path, json)
      expect(described_class.from_file(json_path).to_hash)
        .to eq(lockfile.to_hash)

      yaml_path = File.join(dir, "fontist.lock.yml")
      described_class.write(["Acme Serif"], yaml_path, format: :yaml)
      from_yaml = described_class.from_file(yaml_path)
      expect(from_yaml.formulas.first.key).to eq("acme_serif")
      expect(from_yaml.verify).to be_ok
    end
  end

  it "pins the formula repo commit and verifies it later" do
    with_compliance_sandbox do
      commit = init_compliance_formula_repo
      lockfile = described_class.build(["Acme Serif"])
      expect(lockfile.formula_repo_commit).to eq(commit)
      expect(lockfile.verify).to be_ok

      File.write(Fontist.formulas_repo_path.join("README"), "drift\n")
      run_compliance_git(Fontist.formulas_repo_path, "add", "README")
      run_compliance_git(Fontist.formulas_repo_path, "commit", "-q", "-m",
                         "drift")
      new_commit = run_compliance_git(Fontist.formulas_repo_path, "rev-parse",
                                      "HEAD").strip
      expect(new_commit).not_to eq(commit)

      verification = lockfile.verify
      expect(verification).not_to be_ok
      issue = verification.issues.find do |item|
        item.path == "formula_repo_commit"
      end
      expect(issue.expected).to eq(commit)
      expect(issue.actual).to eq(new_commit)

      expect(lockfile.verify(ignore_repo_commit: true)).to be_ok
    end
  end

  it "detects formula drift after a lockfile is written" do
    with_compliance_sandbox do
      lockfile = described_class.build(["Acme Serif"])
      expect(lockfile.verify).to be_ok

      rewrite_compliance_formula("acme_serif") do |yaml|
        yaml.sub("spdx_license: OFL-1.1-RFN", "spdx_license: OFL-1.1-no-RFN")
      end

      verification = lockfile.verify
      expect(verification).not_to be_ok
      paths = verification.issues.map(&:path)
      expect(paths).to include("formulas.acme_serif.spdx_license")
      expect(paths).to include("formulas.acme_serif.rfn")
      expect(verification.issues.map(&:message).join("\n"))
        .to include("OFL-1.1-RFN")
    end
  end

  it "detects a missing formula during verification" do
    with_compliance_sandbox do
      lockfile = described_class.build(["Acme Serif"])
      File.delete(Fontist.formulas_path.join("acme_serif.yml"))

      verification = lockfile.verify
      expect(verification).not_to be_ok
      issue = verification.issues.find do |item|
        item.path == "formulas.acme_serif"
      end
      expect(issue).not_to be_nil
      expect(issue.actual).to eq("missing")
    end
  end

  it "uses installed font files for OS/2 fsType and SHA-256" do
    with_compliance_sandbox do
      default_lock = described_class.build(["Installed Sample"])
      style = default_lock.formulas.first.fonts.first.styles
        .find { |s| s.font == "ariali.ttf" }
      expect(style.fs_type).to eq(0)
      expect(style.file_sha256).to be_nil

      installed = install_compliance_font(
        "installed_sample", "ariali.ttf",
        "spec/examples/fonts/ariali.ttf"
      )
      installed_lock = described_class.build(["Installed Sample"],
                                             installed: true)
      installed_style = installed_lock.formulas.first.fonts.first.styles
        .find { |s| s.font == "ariali.ttf" }
      expect(installed_style.fs_type).to eq(8)
      expect(installed_style.embedding).to eq(["editable"])
      expect(installed_style.file_sha256)
        .to eq(Digest::SHA256.file(installed).hexdigest)
      bold = installed_lock.formulas.first.fonts.first.styles
        .find { |s| s.font == "DejaVuSerif.ttf" }
      expect(bold.fs_type).to eq(0)
      expect(bold.file_sha256).to be_nil
      expect(installed_lock.verify(installed: true)).to be_ok

      FileUtils.cp(
        Fontist.root_path.join("spec/fixtures/fonts/DejaVuSerif.ttf"),
        installed,
      )
      drift = installed_lock.verify(installed: true)
      expect(drift).not_to be_ok
      expect(drift.issues.map(&:path).join("\n")).to include("fs_type")
    end
  end

  it "selects installed formulas when built with no explicit names" do
    with_compliance_sandbox do
      install_compliance_font("installed_sample", "ariali.ttf",
                              "spec/examples/fonts/ariali.ttf")
      lockfile = described_class.build([], installed: true)
      expect(lockfile.formulas.map(&:key)).to eq(["installed_sample"])
    end
  end

  it "raises for unknown names and empty selections" do
    with_compliance_sandbox do
      expect { described_class.build(["No Such Font"]) }
        .to raise_error(Fontist::Errors::UnsupportedFontError)
      expect { described_class.build([]) }
        .to raise_error(Fontist::Errors::ComplianceError)
      expect { described_class.build([], installed: true) }
        .to raise_error(Fontist::Errors::ComplianceError)
    end
  end
end
