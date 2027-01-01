module Fontist
  module Mcp
    # The fixed set of tools one server (or one-shot call) exposes, plus
    # protocol-level argument checking and the MCP CallToolResult envelope.
    class Toolset
      def initialize(policy: "any")
        @policy = policy.to_s
        unless LICENSE_POLICIES.include?(@policy)
          raise ToolError.new(
            "invalid_arguments",
            "Unsupported license policy '#{policy}'. " \
            "Use one of: #{LICENSE_POLICIES.join(', ')}.",
          )
        end

        @tools = build_tools
      end

      attr_reader :policy

      def tools
        @tools
      end

      def descriptors
        @tools.map(&:descriptor)
      end

      def tool(name)
        @tools.find { |candidate| candidate.name == name }
      end

      def tool!(name)
        tool(name) || raise(UnknownToolError.new(name))
      end

      # Runs one tool call and returns the MCP CallToolResult hash.
      #
      # Unknown tools and invalid arguments raise (protocol errors, which
      # the MCP layer reports as JSON-RPC -32602); execution failures are
      # returned in-band with isError=true so agents can react to them.
      # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
      def call(name, arguments)
        tool = tool!(name)
        arguments = {} if arguments.nil?
        quiet do
          payload = tool.call(arguments)
          success_result(payload)
        rescue InvalidArgumentsError
          raise
        rescue ToolError => e
          error_result(e)
        rescue Errors::GeneralError, FontOperations::Error => e
          error_result(ToolError.new(Mcp.code_for(e), e.message))
        rescue StandardError => e
          error_result(ToolError.new("operation_failed", e.message))
        end
      end

      private

      def build_tools
        [
          SearchFonts.new,
          InstallFont.new(policy: @policy),
          ValidateFonts.new,
          SubsetFont.new,
          InstanceFont.new,
        ]
      end

      # Tool calls never print: MCP stdout carries only protocol messages.
      def quiet
        previous_level = Fontist.ui.level
        previous_interactive = Fontist.interactive?
        Fontist.ui.level = :fatal
        Fontist.interactive = false
        yield
      ensure
        Fontist.ui.level = previous_level
        Fontist.interactive = previous_interactive
      end

      def success_result(payload)
        {
          "content" => [{ "type" => "text",
                          "text" => Canonical.dump(payload) }],
          "structuredContent" => payload,
          "isError" => false,
        }
      end

      def error_result(error)
        payload = { "error" => error.to_payload }
        {
          "content" => [{ "type" => "text",
                          "text" => Canonical.dump(payload) }],
          "structuredContent" => payload,
          "isError" => true,
        }
      end
    end
  end
end
