#!/usr/bin/env ruby
# frozen_string_literal: true

# Example MCP client for `fontist mcp`.
#
# Usage:
#   ruby examples/mcp/client.rb                          # list tools
#   ruby examples/mcp/client.rb search_fonts '{"query":"Space Mono"}'
#   ruby examples/mcp/client.rb subset_font '{"source":"F.ttf","text":"Hi"}'
#
# Set FONTIST_MCP_COMMAND to override the server command, e.g.
#   FONTIST_MCP_COMMAND="bundle exec ruby exe/fontist mcp" \
#     ruby examples/mcp/client.rb

require "json"
require "open3"

PROTOCOL_VERSION = "2025-06-18"

def next_id
  @next_id = (@next_id || 0) + 1
end

# rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
def send_request(stdin, stdout, method, params: nil, notification: false)
  message = { "jsonrpc" => "2.0", "method" => method }
  unless notification
    message["id"] = next_id
  end
  message["params"] = params unless params.nil?
  stdin.puts(JSON.generate(message))
  stdin.flush
  return nil if notification

  line = stdout.gets
  raise "MCP server closed stdout before answering #{method}" unless line

  response = JSON.parse(line)
  if response["error"]
    raise "JSON-RPC error #{response['error']['code']}: " \
          "#{response['error']['message']}"
  end
  response["result"]
end

tool = ARGV.shift
arguments = ARGV.empty? ? {} : JSON.parse(ARGV.shift)
command = if ENV["FONTIST_MCP_COMMAND"]
            ENV["FONTIST_MCP_COMMAND"].split
          else
            ["fontist", "mcp"]
          end

# rubocop:disable-next Metrics/BlockLength
Open3.popen3(*command) do |stdin, stdout, stderr, waiter|
  stderr_thread = Thread.new { stderr.read }

  init = send_request(
    stdin, stdout, "initialize",
    params: {
      "protocolVersion" => PROTOCOL_VERSION,
      "capabilities" => {},
      "clientInfo" => { "name" => "fontist-example-client",
                        "version" => "1.0" },
    }
  )
  send_request(stdin, stdout, "notifications/initialized", notification: true)

  if tool.nil?
    server = init["serverInfo"]
    puts "Connected to #{server['name']} #{server['version']} " \
         "(protocol #{init['protocolVersion']})"
    init.fetch("instructions", "").each_line do |line|
      puts "  #{line}".rstrip
    end
    puts
    tools = send_request(stdin, stdout, "tools/list")["tools"]
    puts "Tools:"
    tools.each do |definition|
      first_line = definition["description"].to_s.lines.first.to_s.strip
      puts "  #{definition['name']}: #{first_line}"
    end
  else
    result = send_request(
      stdin, stdout, "tools/call",
      params: { "name" => tool, "arguments" => arguments }
    )
    puts JSON.pretty_generate(result)
    status = result["isError"] ? 1 : 0
    stdin.close
    exit_code = waiter.value.success? ? status : 1
    warn stderr_thread.value unless stderr_thread.value.to_s.empty?
    exit(exit_code)
  end

  stdin.close
  exit_status = waiter.value
  warn stderr_thread.value unless stderr_thread.value.to_s.empty?
  exit(exit_status.success? ? 0 : 1)
end
