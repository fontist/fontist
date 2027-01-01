require "thor"

module Fontist
  # `fontist mcp`: serve the Fontist MCP agent API over stdin/stdout, or
  # call a single MCP tool and print its stable JSON result.
  class McpCLI < Thor
    include CLI::ClassOptions

    default_task :serve

    def self.exit_on_failure?
      false
    end

    desc "serve", "Run the Fontist MCP server on stdin/stdout"
    long_desc <<-LONGDESC
      Reads newline-delimited JSON-RPC 2.0 messages (MCP stdio transport)
      from stdin and writes one canonical JSON response line per request to
      stdout. Tool output never reaches stdout. All tools are
      non-interactive; installs require explicit accept_licenses consent
      unless the formula is open-licensed.
    LONGDESC
    option :license_policy, type: :string, default: "any",
                            enum: %w[any open],
                            desc: "License policy: any (per-install consent) " \
                                  "or open (open-licensed formulas only)"
    def serve
      handle_class_options(options)
      Fontist::Mcp::Server.new(policy: options[:license_policy]).run
    end

    desc "call TOOL", "Call one MCP tool and print its JSON result"
    long_desc <<-LONGDESC
      Runs TOOL once without starting the server and prints a canonical JSON
      envelope {"ok": true, "tool": ..., "result": ...} or {"ok": false,
      "tool": ..., "error": {"code": ..., "message": ...}}. The exit status
      is 0 on success and matches the fontist CLI statuses for failures
      (e.g. 4 for license errors, 13 for a missing formula).
    LONGDESC
    option :params, type: :string, default: "{}",
                    desc: "JSON object of tool arguments"
    option :license_policy, type: :string, default: "any",
                            enum: %w[any open],
                            desc: "License policy: any or open"
    # rubocop:disable-next Metrics/MethodLength
    def call(tool)
      handle_class_options(options)
      status, payload = Fontist::Mcp::Runner.call(
        tool, options[:params], policy: options[:license_policy]
      )
      $stdout.puts Fontist::Mcp::Canonical.pretty(payload)
      status
    rescue Fontist::Mcp::Error => e
      $stdout.puts Fontist::Mcp::Canonical.pretty(
        "ok" => false, "tool" => tool, "error" => e.to_payload,
      )
      CLI::STATUS_UNKNOWN_ERROR
    end
  end
end
