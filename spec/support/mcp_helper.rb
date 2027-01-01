require "socket"
require "stringio"

# A minimal real HTTP server for local download tests: serves one file's
# bytes for any GET request, so install_font exercises the real downloader
# without network access.
class LocalFontServer
  attr_reader :port

  def initialize(path)
    @path = path
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new { serve }
  end

  def url_for(name)
    "http://127.0.0.1:#{@port}/#{name}"
  end

  def close
    @server.close
  rescue IOError
    nil
  ensure
    @thread&.join(1)
    @thread&.kill
  end

  private

  def serve
    loop do
      client = @server.accept
      handle(client)
    end
  rescue IOError, Errno::EBADF
    nil
  end

  def handle(client)
    while (line = client.gets)
      break if line == "\r\n"
    end
    body = File.binread(@path)
    client.write("HTTP/1.1 200 OK\r\n" \
                 "Content-Type: application/octet-stream\r\n" \
                 "Content-Length: #{body.bytesize}\r\n" \
                 "Connection: close\r\n\r\n")
    client.write(body)
  rescue StandardError
    nil
  ensure
    client.close unless client.closed?
  end
end

module McpSpecHelper
  def mcp_toolset(policy: "any")
    Fontist::Mcp::Toolset.new(policy: policy)
  end

  def mcp_call(name, arguments = {}, policy: "any")
    mcp_toolset(policy: policy).call(name, arguments)
  end

  def mcp_error_code(result)
    expect(result["isError"]).to be true
    result["structuredContent"]["error"]["code"]
  end

  def mcp_server(lines, policy: "any")
    input = StringIO.new("#{lines.join("\n")}\n")
    output = StringIO.new
    status = Fontist::Mcp::Server.new(
      input: input, output: output, policy: policy,
    ).run
    [status, output.string]
  end

  def rpc_line(method, params: nil, id: 1)
    message = { "jsonrpc" => "2.0", "method" => method }
    message["id"] = id unless id.nil?
    message["params"] = params unless params.nil?
    Fontist::JSON.dump(message)
  end

  def rpc_objects(output)
    output.lines.map { |line| Fontist::JSON.parse(line) }
  end

  def run_mcp_cli(*args)
    out = StringIO.new
    err = StringIO.new
    original_out = $stdout
    original_err = $stderr
    $stdout = out
    $stderr = err
    status = Fontist::CLI.start(["mcp", *args])
    [status, out.string, err.string]
  ensure
    $stdout = original_out
    $stderr = original_err
  end

  def write_formula(key, yaml)
    path = Fontist.formulas_path.join("#{key}.yml")
    FileUtils.mkdir_p(path.dirname)
    File.write(path, yaml)
    Fontist::Index.rebuild
    path
  end

  def copy_fixture_font(relative_source, name, dir: nil)
    source = File.expand_path(relative_source, __dir__)
    target = if dir
               Pathname.new(dir).join(name)
             else
               Fontist.fonts_path.join(name)
             end
    FileUtils.mkdir_p(target.dirname)
    FileUtils.cp(source, target)
    target
  end
end

module McpExampleMacro
  MCP_FORMULAS = %w[space_mono roboto andale lato].freeze

  def mcp_it(description, formulas: MCP_FORMULAS, &block)
    it(description) do
      fresh_fonts_and_formulas do
        install_css_formulas(*formulas)
        instance_exec(&block)
      end
    end
  end
end

RSpec.configure do |config|
  config.include McpSpecHelper
  config.extend McpExampleMacro
end
