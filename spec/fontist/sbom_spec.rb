require "spec_helper"
require "digest"
require "rexml/document"

SBOM_ACME_SERIF_SHA = "b8f3a4a7c9f190e0bf0f4682e6d18146" \
                      "e6d34c07533b90a32a19b208766cbb9f".freeze
SBOM_ACME_SCRIPT_SHA1 = "7b25ae2cc28a205edfdfee684d985693" \
                        "6705188058d34423ddb59bb6152d6a6a".freeze
SBOM_ACME_SCRIPT_SHA2 = "b819b6b47ee4dbf66d34747d2f98515e" \
                        "87dfdb56fd98436fb2d90405353945e8".freeze

RSpec.describe Fontist::Sbom do
  let(:formats) { %w[cyclonedx-json cyclonedx-xml spdx-json spdx-xml] }

  def parse_json(content)
    Fontist::JSON.parse(content)
  end

  def xml_root(content)
    REXML::Document.new(content).root
  end

  def namespace_uri(root)
    root.attributes["xmlns"]
  end

  it "emits CycloneDX 1.7 JSON aligned with CISA minimum elements" do
    with_compliance_sandbox do
      commit = init_compliance_formula_repo
      lockfile = described_class.coerce_lockfile(
        Fontist::Lockfile.build(["Acme Serif", "Acme Script",
                                 "Proprietary Sans"]),
      )
      content = described_class.generate(lockfile, format: "cyclonedx-json")
      doc = parse_json(content)

      expect(doc["bomFormat"]).to eq("CycloneDX")
      expect(doc["specVersion"]).to eq("1.7")
      expect(doc["version"]).to eq(1)
      expect(doc["serialNumber"]).to match(/\Aurn:uuid:[0-9a-f-]{36}\z/)

      metadata = doc["metadata"]
      expect(metadata["timestamp"]).to match(/\A\d{4}-\d{2}-\d{2}T/)
      expect(metadata["tools"]["components"].first)
        .to include("type" => "application", "name" => "fontist",
                    "version" => Fontist::VERSION)
      expect(metadata["authors"]).to eq([{ "name" => "Fontist" }])
      root_component = metadata["component"]
      expect(root_component["bom-ref"]).to eq("fontist:root")
      root_props = root_component["properties"].to_h do |prop|
        [prop["name"], prop["value"]]
      end
      expect(root_props["fontist:formula_repo_commit"]).to eq(commit)

      components = doc["components"]
      expect(components.map { |c| c["bom-ref"] }.uniq.size)
        .to eq(components.size)
      expect(components.map { |c| c["type"] }.uniq).to eq(["file"])

      serif_resource = components.find do |component|
        component["bom-ref"] == "fontist:resource:acme_serif:acme_serif_ttf"
      end
      expected_hash = { "alg" => "SHA-256", "content" => SBOM_ACME_SERIF_SHA }
      expect(serif_resource["hashes"]).to eq([expected_hash])
      expect(serif_resource["licenses"])
        .to eq([{ "expression" => "OFL-1.1-RFN" }])
      expect(serif_resource["externalReferences"]).to include(
        "type" => "distribution",
        "url" => "https://fonts.example.org/acme-serif/AcmeSerif-Regular.ttf",
      )
      expect(serif_resource["supplier"]).to eq(
        "name" => "https://example.org/acme-serif/repo",
        "url" => ["https://example.org/acme-serif"],
      )

      archive = components.find do |component|
        component["bom-ref"] ==
          "fontist:resource:acme_script:acme_script_archive"
      end
      expect(archive["hashes"].map { |hash| hash["content"] })
        .to eq([SBOM_ACME_SCRIPT_SHA1, SBOM_ACME_SCRIPT_SHA2])

      bold = components.find do |component|
        component["name"] == "AcmeSerif-Bold.ttf"
      end
      expect(bold["mime-type"]).to eq("font/ttf")
      expect(bold["version"]).to eq("1.000")
      expect(bold["licenses"]).to eq([{ "expression" => "OFL-1.1-RFN" }])
      expect(bold["externalReferences"].map { |ref| ref["type"] })
        .to include("website", "license", "distribution")
      props = bold["properties"].to_h { |prop| [prop["name"], prop["value"]] }
      expect(props).to include(
        "fontist:formula" => "acme_serif",
        "fontist:family" => "Acme Serif",
        "fontist:style" => "Bold",
        "fontist:license_category" => "open",
        "fontist:spdx_license" => "OFL-1.1-RFN",
        "fontist:rfn" => "rfn",
        "fontist:fs_type" => "0x0100",
        "fontist:embedding" => "no-subsetting",
        "fontist:sources" => "google",
        "fontist:resource" => "acme_serif_ttf",
        "fontist:source" => "google",
        "fontist:resource_sha256" =>
          "b8f3a4a7c9f190e0bf0f4682e6d18146e6d34c07533b90a32a19b208766cbb9f",
        "fontist:resource_urls" =>
          "https://fonts.example.org/acme-serif/AcmeSerif-Regular.ttf," \
          "https://mirror.example.org/acme-serif/AcmeSerif-Regular.ttf",
      )
      expect(props["fontist:formula_repo_commit"]).to eq(commit)

      italic = components.find { |c| c["name"] == "AcmeScript-Italic.otf" }
      italic_props = italic["properties"].to_h do |prop|
        [prop["name"], prop["value"]]
      end
      expect(italic["mime-type"]).to eq("font/otf")
      expect(italic_props["fontist:fs_type"]).to eq("0x0004")
      expect(italic_props["fontist:embedding"]).to eq("preview-print")
      expect(italic_props["fontist:rfn"]).to eq("no-rfn")
      expect(italic_props["fontist:sources"]).to eq("archive,google")

      proprietary = components.find do |c|
        c["name"] == "ProprietarySans-Regular.otf"
      end
      expect(proprietary["licenses"])
        .to eq([{ "license" => { "name" => "proprietary" } }])
      proprietary_props = proprietary["properties"].to_h do |prop|
        [prop["name"], prop["value"]]
      end
      expect(proprietary_props["fontist:license_category"])
        .to eq("proprietary")
      expect(proprietary_props["fontist:fs_type"]).to eq("0x0102")
      expect(proprietary_props["fontist:embedding"])
        .to eq("restricted-license,no-subsetting")
      expect(proprietary_props["fontist:sources"]).to eq("apple_cdn")

      refs = components.map { |component| component["bom-ref"] }.sort
      dependencies = doc["dependencies"]
      root_dependency = dependencies.find { |d| d["ref"] == "fontist:root" }
      expect(root_dependency["dependsOn"]).to eq(refs)
      expect(dependencies.map { |d| d["ref"] })
        .to contain_exactly("fontist:root", *refs)
    end
  end

  it "serializes CycloneDX JSON deterministically" do
    with_compliance_sandbox do
      lockfile = Fontist::Lockfile.build(["Acme Serif"])
      first = described_class.generate(lockfile, format: "cyclonedx-json")
      second = described_class.generate(lockfile, format: "cyclonedx-json")
      expect(first).to eq(second)
      first_serial = parse_json(first)["serialNumber"]
      changed = described_class.generate(
        Fontist::Lockfile.build(["Acme Script"]), format: "cyclonedx-json"
      )
      expect(parse_json(changed)["serialNumber"]).not_to eq(first_serial)
    end
  end

  it "emits CycloneDX 1.7 XML with the same data as JSON" do
    with_compliance_sandbox do
      lockfile = Fontist::Lockfile.build(["Acme Serif"])
      json_doc = parse_json(described_class.generate(lockfile,
                                                     format: "cyclonedx-json"))
      xml = described_class.generate(lockfile, format: "cyclonedx-xml")
      expect(xml).to start_with("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")

      root = xml_root(xml)
      expect(root.name).to eq("bom")
      expect(namespace_uri(root)).to eq("http://cyclonedx.org/schema/bom/1.7")
      expect(root.attributes["version"]).to eq("1")
      expect(root.attributes["serialNumber"]).to eq(json_doc["serialNumber"])
      expect(root.elements["metadata/timestamp"].text)
        .to eq(json_doc["metadata"]["timestamp"])

      bold = root.elements.to_a("components/component").find do |component|
        component.elements["name"].text == "AcmeSerif-Bold.ttf"
      end
      expect(bold).not_to be_nil
      expect(bold.attributes["type"]).to eq("file")
      expect(bold.attributes["mime-type"]).to eq("font/ttf")
      expect(bold.elements["licenses/expression"].text)
        .to eq("OFL-1.1-RFN")
      props = bold.elements.to_a("properties/property").to_h do |property|
        [property.attributes["name"], property.text]
      end
      expect(props["fontist:fs_type"]).to eq("0x0100")
      expect(props["fontist:embedding"]).to eq("no-subsetting")
      expect(props["fontist:rfn"]).to eq("rfn")

      resource = root.elements.to_a("components/component").find do |component|
        component.attributes["bom-ref"] ==
          "fontist:resource:acme_serif:acme_serif_ttf"
      end
      expect(resource.elements["hashes/hash"].attributes["alg"])
        .to eq("SHA-256")
      expect(resource.elements["hashes/hash"].text)
        .to eq(SBOM_ACME_SERIF_SHA)

      root_dep = root.elements["dependencies/dependency"]
      expect(root_dep.attributes["ref"]).to eq("fontist:root")
      nested = root_dep.elements.to_a("dependency").map do |dep|
        dep.attributes["ref"]
      end
      expect(nested)
        .to eq(json_doc["dependencies"].first["dependsOn"])
      expect(described_class.generate(lockfile, format: "cyclonedx-xml"))
        .to eq(xml)
    end
  end

  it "emits SPDX 3.0.1 JSON-LD with packages, files and licenses" do
    with_compliance_sandbox do
      lockfile = Fontist::Lockfile.build(["Acme Serif", "Acme Script",
                                          "Proprietary Sans"])
      doc = parse_json(described_class.generate(lockfile, format: "spdx-json"))

      expect(doc["@context"])
        .to eq("https://spdx.org/rdf/3.0.1/spdx-context.jsonld")
      graph = doc["@graph"]
      creation = graph.find { |node| node["type"] == "CreationInfo" }
      expect(creation["specVersion"]).to eq("3.0.1")
      expect(creation["created"]).to match(/\A\d{4}-\d{2}-\d{2}T/)
      expect(creation["createdBy"]).to eq([graph.first["createdBy"].first])

      document = graph.find { |node| node["type"] == "SpdxDocument" }
      expect(document["profileConformance"])
        .to include("core", "software", "licensing")
      sbom = graph.find { |node| node["type"] == "software_Sbom" }
      expect(sbom["software_sbomType"]).to eq(["analyzed"])
      expect(document["rootElement"]).to eq([sbom["spdxId"]])

      packages = graph.select { |node| node["type"] == "software_Package" }
      expect(packages.map { |pkg| pkg["name"] })
        .to contain_exactly("Acme Serif", "Acme Script", "Proprietary Sans")
      serif = packages.find { |pkg| pkg["name"] == "Acme Serif" }
      expect(serif["software_packageVersion"]).to eq("1.000")
      expect(serif["software_downloadLocation"])
        .to eq("https://downloads.example.org/acme-script-1.0.zip")
        .or eq("https://fonts.example.org/acme-serif/AcmeSerif-Regular.ttf")
      expect(serif["suppliedBy"]).to match(/#supplier-acme_serif\z/)
      supplier_ids = graph.select do |node|
        node["type"] == "Organization" &&
          node["spdxId"] == serif["suppliedBy"]
      end
      expect(supplier_ids.first["name"])
        .to eq("https://example.org/acme-serif/repo")
      expect(serif["verifiedUsing"].map { |hash| hash["algorithm"] }.uniq)
        .to eq(["sha256"])
      expect(serif["verifiedUsing"].map { |hash| hash["hashValue"] })
        .to include(SBOM_ACME_SERIF_SHA)
      expect(serif["comment"]).to include("fontist:license_category=open")
      expect(serif["comment"]).to include("fontist:rfn=rfn")
      expect(serif["comment"]).to include("fontist:fs_type=0x0000,0x0100")

      files = graph.select { |node| node["type"] == "software_File" }
      expect(files.map { |file| file["name"] }).to include(
        "AcmeSerif-Bold.ttf", "AcmeScript-Italic.otf",
        "ProprietarySans-Regular.otf"
      )
      bold = files.find { |file| file["name"] == "AcmeSerif-Bold.ttf" }
      expect(bold["contentType"]).to eq("font/ttf")
      expect(bold["comment"]).to include("fontist:fs_type=0x0100")
      expect(bold["comment"]).to include("fontist:embedding=no-subsetting")
      expect(bold["comment"]).to include("fontist:rfn=rfn")
      expect(bold["comment"])
        .to include("fontist:resource_urls=https://fonts.example.org/acme-serif/AcmeSerif-Regular.ttf")

      licenses = graph.select do |node|
        node["type"] == "simplelicensing_LicenseExpression"
      end
      expect(licenses.map { |node| node["simplelicensing_licenseExpression"] })
        .to contain_exactly("OFL-1.1-RFN", "OFL-1.1-no-RFN")

      relationships = graph.select { |node| node["type"] == "Relationship" }
      expect(relationships.map { |rel| rel["relationshipType"] })
        .to include("contains", "hasDeclaredLicense")
      expect(relationships.count do |rel|
        rel["relationshipType"] == "contains"
      end)
        .to eq(3)
      expect(graph.filter_map { |node| node["spdxId"] }.uniq.size)
        .to eq(graph.count { |node| node["spdxId"] })
      expect(described_class.generate(lockfile, format: "spdx-json"))
        .to eq(described_class.generate(lockfile, format: "spdx-json"))
    end
  end

  it "emits SPDX 3.0.1 XML rendering the same graph" do
    with_compliance_sandbox do
      lockfile = Fontist::Lockfile.build(["Acme Serif"])
      json_doc = parse_json(described_class.generate(lockfile,
                                                     format: "spdx-json"))
      xml = described_class.generate(lockfile, format: "spdx-xml")
      expect(xml).to start_with("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")

      root = xml_root(xml)
      expect(root.name).to eq("spdxDocument")
      expect(namespace_uri(root)).to eq("https://spdx.org/rdf/3.0.1/")
      expect(root.attributes["specVersion"]).to eq("3.0.1")

      elements = root.elements.to_a("elements/element")
      expect(elements.size).to eq(json_doc["@graph"].size)
      expect(elements.map { |el| el.attributes["type"] })
        .to include("CreationInfo", "Tool", "Organization", "SpdxDocument",
                    "software_Sbom", "software_Package", "software_File",
                    "simplelicensing_LicenseExpression", "Relationship")

      package = elements.find do |el|
        el.attributes["type"] == "software_Package"
      end
      expect(package.elements["name"].text).to eq("Acme Serif")
      expect(package.attributes["suppliedBy"])
        .to match(/#supplier-acme_serif\z/)
      expect(package.elements["comment"].text)
        .to include("fontist:fs_type=0x0000,0x0100")
      expect(package.elements.to_a("verifiedUsing").first
        .attributes["algorithm"]).to eq("sha256")

      file = elements.find do |el|
        el.attributes["type"] == "software_File" &&
          el.elements["name"].text == "AcmeSerif-Bold.ttf"
      end
      expect(file.elements["contentType"].text).to eq("font/ttf")
      expect(file.elements["comment"].text).to include("fontist:rfn=rfn")

      relationship = elements.find do |el|
        el.attributes["type"] == "Relationship" &&
          el.attributes["relationshipType"] == "hasDeclaredLicense"
      end
      expect(relationship.elements.to_a("to").first.text)
        .to include("#license-")
      expect(described_class.generate(lockfile, format: "spdx-xml"))
        .to eq(xml)
    end
  end

  it "includes installed file hashes when the lockfile was built installed" do
    with_compliance_sandbox do
      installed = install_compliance_font(
        "installed_sample", "ariali.ttf",
        "spec/examples/fonts/ariali.ttf"
      )
      lockfile = Fontist::Lockfile.build(["Installed Sample"],
                                         installed: true)
      doc = parse_json(described_class.generate(lockfile,
                                                format: "cyclonedx-json"))
      component = doc["components"].find { |c| c["name"] == "ariali.ttf" }
      expect(component["hashes"]).to eq([{
                                          "alg" => "SHA-256",
                                          "content" => Digest::SHA256.file(installed).hexdigest,
                                        }])
      props = component["properties"].to_h { |p| [p["name"], p["value"]] }
      expect(props["fontist:fs_type"]).to eq("0x0008")
      expect(props["fontist:embedding"]).to eq("editable")
    end
  end

  it "writes all formats from a lockfile file and rejects unknown formats" do
    with_compliance_sandbox do |dir|
      lockfile_path = File.join(dir, "fontist.lock.json")
      Fontist::Lockfile.write(["Acme Serif"], lockfile_path)

      formats.each do |format|
        output = File.join(dir, "sbom.#{format}")
        described_class.write(lockfile_path, format: format, output: output)
        expect(File.size(output)).to be > 0
      end
      expect { described_class.generate(lockfile_path, format: "bogus") }
        .to raise_error(Fontist::Errors::ComplianceError)
    end
  end
end
