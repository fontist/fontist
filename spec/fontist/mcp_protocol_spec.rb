require "spec_helper"
require "fontist/cli"

RSpec.describe Fontist::Mcp::Server do
  let(:initialize_params) do
    {
      "protocolVersion" => "2025-06-18",
      "capabilities" => {},
      "clientInfo" => { "name" => "fontist-spec", "version" => "1.0" },
    }
  end

  def tool_call_line(name, arguments, id)
    rpc_line("tools/call", params: { "name" => name,
                                     "arguments" => arguments }, id: id)
  end

  mcp_it "performs the initialize handshake",
         formulas: %w[space_mono] do
    params = initialize_params.merge("protocolVersion" => "2025-03-26")
    lines = []
    lines << rpc_line("initialize", params: params, id: 1)
    lines << rpc_line("notifications/initialized", id: nil)
    status, output = mcp_server(lines)

    expect(status).to eq(Fontist::CLI::STATUS_SUCCESS)
    responses = rpc_objects(output)
    expect(responses.size).to eq(1)
    response = responses.first
    expect(response["jsonrpc"]).to eq("2.0")
    expect(response["id"]).to eq(1)
    result = response["result"]
    expect(result["protocolVersion"]).to eq("2025-03-26")
    expect(result["capabilities"]).to eq("tools" => { "listChanged" => false })
    expect(result["serverInfo"]).to include(
      "name" => "fontist",
      "title" => "Fontist",
      "version" => Fontist::VERSION,
    )
    expect(result["instructions"]).to include("non-interactive")
  end

  mcp_it "answers an unsupported protocol version with a supported one",
         formulas: %w[space_mono] do
    params = initialize_params.merge("protocolVersion" => "1999-01-01")
    _, output = mcp_server([rpc_line("initialize", params: params, id: 1)])

    result = rpc_objects(output).first["result"]
    expect(result["protocolVersion"]).to eq(Fontist::Mcp::PROTOCOL_VERSION)
  end

  mcp_it "lists every tool with stable schemas and annotations",
         formulas: %w[space_mono] do
    lines = []
    lines << rpc_line("initialize", params: initialize_params, id: 1)
    lines << rpc_line("ping", id: 2)
    lines << rpc_line("tools/list", id: 3)
    _, first_output = mcp_server(lines)
    _, second_output = mcp_server(lines)

    expect(first_output).to eq(second_output)
    responses = rpc_objects(first_output)
    expect(responses[1]["result"]).to eq({})
    tools = responses[2]["result"]["tools"]
    expect(tools.map { |tool| tool["name"] })
      .to eq(Fontist::Mcp::TOOL_NAMES)
    tools.each do |tool|
      expect(tool["description"]).to be_a(String)
      expect(tool["inputSchema"]["type"]).to eq("object")
      expect(tool["inputSchema"]["additionalProperties"]).to be false
      expect(tool["annotations"]).to include("readOnlyHint")
    end

    search = tools.find { |tool| tool["name"] == "search_fonts" }
    expect(search["inputSchema"]["properties"].keys)
      .to contain_exactly("query", "format", "variable", "axes", "license",
                          "limit")
    install = tools.find { |tool| tool["name"] == "install_font" }
    expect(install["inputSchema"]["required"]).to eq(["name"])
    expect(install["annotations"]).to include(
      "readOnlyHint" => false,
      "openWorldHint" => true,
    )
  end

  mcp_it "calls search_fonts and returns text and structured content",
         formulas: %w[space_mono] do
    lines = []
    lines << rpc_line("initialize", params: initialize_params, id: 1)
    lines << tool_call_line("search_fonts", { "query" => "space" }, 2)
    _, output = mcp_server(lines)

    result = rpc_objects(output)[1]["result"]
    expect(result["isError"]).to be false
    payload = result["structuredContent"]
    expect(payload["count"]).to eq(1)
    expect(payload["fonts"].first).to include(
      "key" => "google/space_mono",
      "name" => "space_mono",
      "fonts" => ["Space Mono"],
      "license_type" => "open",
      "variable" => false,
    )
    content = [{ "type" => "text",
                 "text" => Fontist::Mcp::Canonical.dump(payload) }]
    expect(result["content"]).to eq(content)
  end

  mcp_it "reports parse, request, method and params errors as JSON-RPC errors",
         formulas: %w[space_mono] do
    lines = []
    lines << "{not json"
    lines << '{"jsonrpc":"1.0","id":1,"method":"ping"}'
    lines << rpc_line("no/such/method", id: 2)
    lines << tool_call_line("no_such_tool", {}, 3)
    lines << tool_call_line("search_fonts", { "limit" => 0 }, 4)
    lines << rpc_line("tools/call", params: "not-an-object", id: 5)
    _, output = mcp_server(lines)

    responses = rpc_objects(output)
    codes = responses.map { |response| response.dig("error", "code") }
    expect(codes).to eq(
      [-32_700, -32_600, -32_601, -32_602, -32_602, -32_602],
    )
    expect(responses[2]["error"]["message"]).to include("Method not found")
    expect(responses[3]["error"]["message"]).to include("Unknown tool")
    expect(responses[3]["error"]["data"]).to eq("code" => "unknown_tool")
    expect(responses[4]["error"]["message"]).to include("arguments.limit")
    expect(responses[4]["error"]["data"]).to eq("code" => "invalid_arguments")
  end

  mcp_it "returns tool execution failures in-band and keeps serving",
         formulas: %w[space_mono] do
    lines = []
    args = { "source" => "/nonexistent/font.ttf", "text" => "Hi" }
    lines << tool_call_line("subset_font", args, 1)
    lines << rpc_line("ping", id: 2)
    _, output = mcp_server(lines)

    responses = rpc_objects(output)
    result = responses[0]["result"]
    expect(result["isError"]).to be true
    error = result["structuredContent"]["error"]
    expect(error["code"]).to eq("source_not_found")
    expect(result["content"].first["text"]).to include("source_not_found")
    expect(responses[1]["result"]).to eq({})
  end

  mcp_it "never writes tool output to stdout", formulas: %w[andale] do
    lines = []
    lines << tool_call_line("install_font", { "name" => "Andale Mono" }, 1)
    lines << tool_call_line(
      "validate_fonts", { "paths" => ["/nonexistent/font.ttf"] }, 2
    )
    _, output = mcp_server(lines)

    output_lines = output.lines
    expect(output_lines.size).to eq(2)
    responses = output_lines.map { |line| Fontist::JSON.parse(line) }
    expect(responses[0]["result"]["isError"]).to be true
    expect(responses[0]["result"]["structuredContent"]["error"]["code"])
      .to eq("license_required")
    expect(responses[1]["result"]["isError"]).to be false
    expect(responses[1]["result"]["structuredContent"]["valid"]).to eq(0)
  end
end
