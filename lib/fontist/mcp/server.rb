module Fontist
  module Mcp
    # Stdio MCP server: reads newline-delimited JSON-RPC 2.0 messages and
    # writes one canonical JSON response line per request. Nothing else is
    # written to output.
    class Server
      def initialize(input: $stdin, output: $stdout, policy: "any",
                     protocol: nil)
        @input = input
        @output = output
        @protocol = protocol || Protocol.new(Toolset.new(policy: policy))
      end

      # @return [Integer] CLI status: 0 when the input stream ends
      def run
        @input.each_line do |line|
          line = line.strip
          next if line.empty?

          response = @protocol.handle_line(line)
          next unless response

          @output.write(Canonical.dump(response))
          @output.write("\n")
          @output.flush
        end
        CLI::STATUS_SUCCESS
      end
    end
  end
end
