require "spec_helper"
require "fontisan"
require "digest"

RSpec.describe "Fontist MCP tools" do
  let(:dejavu) do
    File.expand_path("../fixtures/fonts/DejaVuSerif.ttf", __dir__)
  end
  let(:variable_font) do
    File.expand_path(
      "../fixtures/fonts/MonaSansVF/MonaSansMonoVF[wght].ttf", __dir__
    )
  end

  describe "search_fonts" do
    mcp_it "finds a family by substring with its license and metadata" do
      result = mcp_call("search_fonts", { "query" => "space" })

      expect(result["isError"]).to be false
      payload = result["structuredContent"]
      expect(payload["total"]).to eq(1)
      expect(payload["fonts"]).to eq([{
                                       "key" => "google/space_mono",
                                       "name" => "space_mono",
                                       "fonts" => ["Space Mono"],
                                       "formats" => %w[ttf woff2],
                                       "axes" => [],
                                       "variable" => false,
                                       "license" => "open (OFL-1.1-no-RFN)",
                                       "license_type" => "open",
                                       "restricted" => false,
                                     }])
    end

    mcp_it "filters by variable axes, format and license" do
      variable = mcp_call("search_fonts", { "variable" => true })
      expect(variable["structuredContent"]["fonts"].map { |f| f["key"] })
        .to include("google/roboto")
      expect(variable["structuredContent"]["fonts"].map { |f| f["key"] })
        .not_to include("google/space_mono")
      roboto = variable["structuredContent"]["fonts"]
        .find { |f| f["key"] == "google/roboto" }
      expect(roboto["axes"]).to eq(%w[wdth wght])
      expect(roboto["variable"]).to be true

      axes = mcp_call("search_fonts", { "axes" => %w[wght wdth] })
      expect(axes["structuredContent"]["fonts"].map { |f| f["key"] })
        .to eq(["google/roboto"])

      woff2 = mcp_call("search_fonts", { "format" => "woff2" })
      expect(woff2["structuredContent"]["fonts"].map { |f| f["key"] })
        .to contain_exactly("google/lato", "google/roboto",
                            "google/space_mono")

      open = mcp_call("search_fonts", { "license" => "open" })
      expect(open["structuredContent"]["fonts"].map { |f| f["key"] })
        .not_to include("andale")
      proprietary = mcp_call("search_fonts", { "license" => "proprietary" })
      expect(proprietary["structuredContent"]["fonts"].map { |f| f["key"] })
        .to eq(["andale"])
    end

    mcp_it "caps results deterministically and reports the total" do
      result = mcp_call("search_fonts", { "limit" => 2 })

      payload = result["structuredContent"]
      expect(payload["total"]).to eq(4)
      expect(payload["count"]).to eq(2)
      expect(payload["fonts"].map do |f|
        f["key"]
      end).to eq(%w[andale google/lato])
      expect(mcp_call("search_fonts", { "limit" => 2 })).to eq(result)
    end

    mcp_it "returns an empty list for an unknown query" do
      result = mcp_call("search_fonts", { "query" => "zzz-no-such-font" })

      expect(result["structuredContent"]).to eq(
        "total" => 0, "count" => 0, "fonts" => [],
      )
    end

    mcp_it "rejects invalid arguments as protocol errors" do
      expect { mcp_call("search_fonts", { "limit" => 0 }) }
        .to raise_error(Fontist::Mcp::InvalidArgumentsError, /limit/)
      expect { mcp_call("search_fonts", { "bogus" => true }) }
        .to raise_error(Fontist::Mcp::InvalidArgumentsError,
                        /unknown argument 'bogus'/)
      expect { mcp_call("search_fonts", { "query" => 3 }) }
        .to raise_error(Fontist::Mcp::InvalidArgumentsError,
                        /query must be a string/)
    end
  end

  describe "validate_fonts" do
    mcp_it "validates explicit paths in order and reports invalid files" do
      Dir.mktmpdir("fontist-mcp-validate") do |dir|
        broken = File.join(dir, "broken.ttf")
        missing = File.join(dir, "missing.ttf")
        File.binwrite(broken, "not a font")

        result = mcp_call("validate_fonts", {
                            "paths" => [dejavu, broken, missing],
                          })
        payload = result["structuredContent"]
        expect(payload["total"]).to eq(3)
        expect(payload["valid"]).to eq(1)
        expect(payload["invalid"]).to eq(2)
        expect(payload["results"].map { |r| r["path"] })
          .to eq([dejavu, broken, missing])

        good = payload["results"][0]
        expect(good["valid"]).to be true
        expect(good["family_name"]).to eq("DejaVu Serif")
        expect(good["file_size"]).to eq(File.size(dejavu))
        expect(good).not_to have_key("time_taken")

        expect(payload["results"][1]["valid"]).to be false
        expect(payload["results"][1]["error_message"]).not_to be_empty
        expect(payload["results"][2]["valid"]).to be false
        expect(payload["results"][2]["error_message"])
          .to include("not found")
      end
    end

    mcp_it "validates the fonts installed in the fontist library by default" do
      target = Fontist.fonts_path.join("sample", "sample.ttf")
      FileUtils.mkdir_p(target.dirname)
      FileUtils.cp(dejavu, target)

      result = mcp_call("validate_fonts", {})

      payload = result["structuredContent"]
      expect(payload["total"]).to eq(1)
      expect(payload["valid"]).to eq(1)
      expect(payload["results"].first["path"]).to eq(target.to_s)
      expect(payload["results"].first["family_name"]).to eq("DejaVu Serif")
    end
  end

  describe "subset_font" do
    mcp_it "subsets by text and returns deterministic path metadata" do
      Dir.mktmpdir("fontist-mcp-subset") do |dir|
        source = File.join(dir, "DejaVu.ttf")
        FileUtils.cp(dejavu, source)
        output = File.join(dir, "subset.ttf")

        result = mcp_call("subset_font", {
                            "source" => source, "text" => "Hi",
                            "output" => output
                          })
        payload = result["structuredContent"]
        expect(payload["source"]).to eq(File.expand_path(source))
        expect(payload["output"]).to eq(File.expand_path(output))
        expect(payload["bytes"]).to eq(File.size(output))
        expect(payload["sha256"]).to eq(Digest::SHA256.file(output).hexdigest)

        keys = Fontisan::FontLoader.load(output).table("cmap")
          .unicode_mappings.keys.sort
        expect(keys).to eq([0x48, 0x69])

        repeat = mcp_call("subset_font", {
                            "source" => source, "text" => "Hi",
                            "output" => output
                          })
        expect(repeat["structuredContent"]).to eq(payload)
      end
    end

    mcp_it "defaults the output path next to the source" do
      Dir.mktmpdir("fontist-mcp-subset-default") do |dir|
        source = File.join(dir, "DejaVu.ttf")
        FileUtils.cp(dejavu, source)

        result = mcp_call("subset_font", {
                            "source" => source, "unicodes" => "U+0041-0043"
                          })
        output = File.join(dir, "DejaVu-subset.ttf")
        expect(result["structuredContent"]["output"])
          .to eq(File.expand_path(output))
        expect(Fontisan::FontLoader.load(output).table("cmap")
          .unicode_mappings.keys.sort).to eq([0x41, 0x42, 0x43])
      end
    end

    mcp_it "rejects overwriting the source and missing characters" do
      Dir.mktmpdir("fontist-mcp-subset-errors") do |dir|
        source = File.join(dir, "DejaVu.ttf")
        FileUtils.cp(dejavu, source)

        expect do
          mcp_call("subset_font", { "source" => source, "text" => "Hi",
                                    "output" => source })
        end.to raise_error(Fontist::Mcp::InvalidArgumentsError, /overwrite/)
        expect { mcp_call("subset_font", { "source" => source }) }
          .to raise_error(Fontist::Mcp::InvalidArgumentsError, /unicodes/)
        expect do
          mcp_call("subset_font", { "source" => source,
                                    "unicodes" => "nonsense" })
        end.to raise_error(Fontist::Mcp::InvalidArgumentsError, /unicode/)

        no_glyph = mcp_call("subset_font", {
                              "source" => source,
                              "unicodes" => "U+4E00",
                              "output" => File.join(dir, "none.ttf"),
                            })
        expect(mcp_error_code(no_glyph)).to eq("operation_failed")

        missing = mcp_call("subset_font", {
                             "source" => File.join(dir, "nope.ttf"),
                             "text" => "Hi",
                           })
        expect(mcp_error_code(missing)).to eq("source_not_found")
        expect(missing["structuredContent"]["error"]["message"])
          .to include("nope.ttf")
      end
    end
  end

  describe "instance_font" do
    mcp_it "instances a variable font at the requested coordinates" do
      Dir.mktmpdir("fontist-mcp-instance") do |dir|
        source = File.join(dir, "MonaSansMonoVF[wght].ttf")
        FileUtils.cp(variable_font, source)

        result = mcp_call("instance_font", {
                            "source" => source,
                            "coordinates" => { "wght" => 300 },
                          })
        payload = result["structuredContent"]
        output = File.join(dir, "MonaSansMonoVF-wght300.ttf")
        expect(payload["output"]).to eq(File.expand_path(output))
        expect(payload["coordinates"]).to eq("wght" => 300.0)
        expect(payload["bytes"]).to eq(File.size(output))
        expect(payload["sha256"])
          .to eq(Digest::SHA256.file(output).hexdigest)

        font = Fontisan::FontLoader.load(output)
        expect(font.has_table?("fvar")).to be false
        expect(font.table("OS/2").us_weight_class).to eq(300)

        repeat = mcp_call("instance_font", {
                            "source" => source,
                            "coordinates" => { "wght" => 300 },
                          })
        expect(repeat["structuredContent"]["sha256"]).to eq(payload["sha256"])
      end
    end

    mcp_it "accepts string coordinates and explicit output paths" do
      Dir.mktmpdir("fontist-mcp-instance-string") do |dir|
        source = File.join(dir, "MonaSansMonoVF[wght].ttf")
        output = File.join(dir, "bold.ttf")
        FileUtils.cp(variable_font, source)

        result = mcp_call("instance_font", {
                            "source" => source,
                            "coordinates" => "wght=700",
                            "output" => output,
                          })
        expect(result["isError"]).to be false
        expect(Fontisan::FontLoader.load(output).table("OS/2")
          .us_weight_class).to eq(700)
      end
    end

    mcp_it "reports font axis errors and rejects malformed coordinates" do
      Dir.mktmpdir("fontist-mcp-instance-errors") do |dir|
        source = File.join(dir, "MonaSansMonoVF[wght].ttf")
        FileUtils.cp(variable_font, source)

        out_of_range = mcp_call("instance_font", {
                                  "source" => source,
                                  "coordinates" => { "wght" => 1000 },
                                  "output" => File.join(dir, "x.ttf"),
                                })
        expect(mcp_error_code(out_of_range)).to eq("instance_failed")
        expect(out_of_range["structuredContent"]["error"]["message"])
          .to include("out of range")

        unknown_axis = mcp_call("instance_font", {
                                  "source" => source,
                                  "coordinates" => "wdth=90",
                                  "output" => File.join(dir, "y.ttf"),
                                })
        expect(mcp_error_code(unknown_axis)).to eq("instance_failed")
        expect(unknown_axis["structuredContent"]["error"]["message"])
          .to include("no axis 'wdth'")

        expect do
          mcp_call("instance_font", { "source" => source,
                                      "coordinates" => "wght:300" })
        end.to raise_error(Fontist::Mcp::InvalidArgumentsError,
                           /Invalid instance/)
        expect do
          mcp_call("instance_font", { "source" => source,
                                      "coordinates" => {} })
        end.to raise_error(Fontist::Mcp::InvalidArgumentsError,
                           /at least one axis/)
        expect do
          mcp_call("instance_font", { "source" => source,
                                      "coordinates" => { "wght" => "bold" } })
        end.to raise_error(Fontist::Mcp::InvalidArgumentsError,
                           /must be a number/)
      end
    end
  end

  describe "install_font" do
    mcp_it "requires explicit consent for a licensed formula",
           formulas: %w[andale] do
      result = mcp_call("install_font", { "name" => "Andale Mono" })

      expect(mcp_error_code(result)).to eq("license_required")
      error = result["structuredContent"]["error"]
      expect(error["details"]["formulas"]).to include(
        "formula" => "andale",
        "license" => "proprietary",
        "license_type" => "proprietary",
        "restricted" => false,
      )
      expect(error["message"]).to include("accept_licenses")
      expect(Dir.glob(Fontist.fonts_path.join("**", "*"))).to be_empty
    end

    mcp_it "denies proprietary formulas under the open license policy",
           formulas: %w[andale] do
      result = mcp_call("install_font", { "name" => "Andale Mono" },
                        policy: "open")

      expect(mcp_error_code(result)).to eq("license_policy_denied")
      error = result["structuredContent"]["error"]
      expect(error["details"]["policy"]).to eq("open")
      available = [{ "formula" => "andale", "license" => "proprietary" }]
      expect(error["details"]["available"]).to eq(available)
      expect(Dir.glob(Fontist.fonts_path.join("**", "*"))).to be_empty
    end

    mcp_it "reports a license selector that matches no formula",
           formulas: %w[space_mono] do
      result = mcp_call("install_font", {
                          "name" => "Space Mono",
                          "license" => "MIT",
                        })

      expect(mcp_error_code(result)).to eq("license_not_available")
      expect(result["structuredContent"]["error"]["message"])
        .to include("MIT")
    end

    mcp_it "rejects an unsupported license policy" do
      expect { mcp_toolset(policy: "strict") }
        .to raise_error(Fontist::Mcp::ToolError, /license policy/)
    end
  end

  describe "one-shot CLI calls" do
    mcp_it "prints a stable JSON envelope and exits zero on success" do
      status, out, err = run_mcp_cli(
        "call", "search_fonts", "--params", '{"query":"space"}'
      )

      expect([status, err]).to eq([0, ""])
      payload = Fontist::JSON.parse(out)
      expect(payload["ok"]).to be true
      expect(payload["tool"]).to eq("search_fonts")
      expect(payload["result"]["fonts"].first["key"])
        .to eq("google/space_mono")

      _, repeat, = run_mcp_cli(
        "call", "search_fonts", "--params", '{"query":"space"}'
      )
      expect(repeat).to eq(out)
    end

    mcp_it "maps license errors to exit code 4", formulas: %w[andale] do
      status, out, err = run_mcp_cli(
        "call", "install_font", "--params", '{"name":"Andale Mono"}'
      )

      expect([status, err]).to eq([4, ""])
      payload = Fontist::JSON.parse(out)
      expect(payload["ok"]).to be false
      expect(payload["error"]["code"]).to eq("license_required")

      status, out, = run_mcp_cli(
        "call", "install_font", "--params", '{"name":"Andale Mono"}',
        "--license-policy", "open"
      )
      expect(status).to eq(4)
      expect(Fontist::JSON.parse(out)["error"]["code"])
        .to eq("license_policy_denied")
    end

    mcp_it "maps a missing source to exit code 1" do
      status, out, err = run_mcp_cli(
        "call", "subset_font", "--params",
        '{"source":"/nonexistent/font.ttf","text":"Hi"}'
      )

      expect([status, err]).to eq([1, ""])
      payload = Fontist::JSON.parse(out)
      expect(payload["ok"]).to be false
      expect(payload["error"]["code"]).to eq("source_not_found")
    end

    mcp_it "reports invalid JSON params and unknown tools" do
      status, out, = run_mcp_cli("call", "search_fonts", "--params", "oops")
      expect(status).to eq(1)
      expect(Fontist::JSON.parse(out)["error"]["code"])
        .to eq("invalid_arguments")

      status, out, = run_mcp_cli("call", "no_such_tool")
      expect(status).to eq(1)
      expect(Fontist::JSON.parse(out)["error"]["code"])
        .to eq("unknown_tool")
    end
  end
end
