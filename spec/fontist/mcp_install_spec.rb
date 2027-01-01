require "spec_helper"

RSpec.describe "MCP install_font with local downloads" do
  let(:source_font) do
    File.expand_path("../examples/fonts/overpass-regular.otf", __dir__)
  end

  def open_formula(url)
    <<~YAML
      ---
      name: Open Probe
      schema_version: 5
      open_license: "SIL Open Font License 1.1"
      spdx_license: OFL-1.1
      resources:
        otf:
          source: google
          family: Open Probe
          files:
          - #{url}
          urls:
          - #{url}
          format: otf
      fonts:
      - name: Open Probe
        styles:
        - family_name: Open Probe
          type: Regular
          full_name: Open Probe
          post_script_name: OpenProbe-Regular
          font: OpenProbe.otf
          formats:
          - otf
    YAML
  end

  def proprietary_formula(url)
    <<~YAML
      ---
      name: Probe Proprietary
      schema_version: 5
      requires_license_agreement: "Test license for the MCP install spec."
      resources:
        otf:
          source: google
          family: Probe Proprietary
          files:
          - #{url}
          urls:
          - #{url}
          format: otf
      fonts:
      - name: Probe Proprietary
        styles:
        - family_name: Probe Proprietary
          type: Regular
          full_name: Probe Proprietary
          post_script_name: ProbeProprietary-Regular
          font: ProbeProprietary.otf
          formats:
          - otf
    YAML
  end

  mcp_it "installs an open formula under the open policy without consent",
         formulas: %w[space_mono] do
    server = LocalFontServer.new(source_font)
    begin
      write_formula("open_probe", open_formula(server.url_for("OpenProbe.otf")))

      result = mcp_call("install_font", { "name" => "Open Probe" },
                        policy: "open")

      expect(result["isError"]).to be false
      payload = result["structuredContent"]
      expect(payload["name"]).to eq("Open Probe")
      expect(payload["license_policy"]).to eq("open")
      expect(payload["license_accepted"]).to be false
      expect(payload["paths"].size).to eq(1)
      installed = payload["paths"].first
      expect(installed).to end_with("OpenProbe.otf")
      expect(File.exist?(installed)).to be true
      expect(File.binread(installed)).to eq(File.binread(source_font))
    ensure
      server.close
    end
  end

  mcp_it "enforces license consent and the open policy for a proprietary font",
         formulas: %w[space_mono] do
    server = LocalFontServer.new(source_font)
    begin
      write_formula(
        "probe_proprietary",
        proprietary_formula(server.url_for("ProbeProprietary.otf")),
      )

      refused = mcp_call("install_font", { "name" => "Probe Proprietary" })
      expect(refused["structuredContent"]["error"]["code"])
        .to eq("license_required")
      expect(Dir.glob(Fontist.fonts_path.join("**", "*"))).to be_empty

      denied = mcp_call("install_font", {
                          "name" => "Probe Proprietary",
                          "accept_licenses" => true,
                        }, policy: "open")
      expect(denied["structuredContent"]["error"]["code"])
        .to eq("license_policy_denied")
      expect(Dir.glob(Fontist.fonts_path.join("**", "*"))).to be_empty

      accepted = mcp_call("install_font", {
                            "name" => "Probe Proprietary",
                            "accept_licenses" => true,
                          })
      expect(accepted["isError"]).to be false
      payload = accepted["structuredContent"]
      expect(payload["license_accepted"]).to be true
      expect(payload["paths"].size).to eq(1)
      expect(File.exist?(payload["paths"].first)).to be true
      expect(File.binread(payload["paths"].first))
        .to eq(File.binread(source_font))
    ensure
      server.close
    end
  end

  mcp_it "supports the one-shot CLI against a local download",
         formulas: %w[space_mono] do
    server = LocalFontServer.new(source_font)
    begin
      write_formula("open_probe", open_formula(server.url_for("OpenProbe.otf")))

      status, out, err = run_mcp_cli(
        "call", "install_font", "--params", '{"name":"Open Probe"}',
        "--license-policy", "open"
      )

      expect([status, err]).to eq([0, ""])
      payload = Fontist::JSON.parse(out)
      expect(payload["ok"]).to be true
      expect(payload["result"]["license_policy"]).to eq("open")
      expect(File.exist?(payload["result"]["paths"].first)).to be true
    ensure
      server.close
    end
  end
end
