module Fontist
  module Mcp
    # One-shot tool invocation behind `fontist mcp call`: returns a stable
    # JSON envelope and the matching CLI exit status.
    class Runner
      def self.call(tool_name, params_json, policy: "any")
        new(policy: policy).call(tool_name, params_json)
      end

      def initialize(policy: "any")
        @toolset = Toolset.new(policy: policy)
      end

      # @return [Array(Integer, Hash)] CLI status and JSON-ready envelope
      # rubocop:disable-next Metrics/MethodLength
      def call(tool_name, params_json)
        arguments = parse_params(params_json)
        result = @toolset.call(tool_name, arguments)
        if result["isError"]
          failure_from_result(tool_name, result)
        else
          [CLI::STATUS_SUCCESS,
           { "ok" => true, "tool" => tool_name,
             "result" => result["structuredContent"] }]
        end
      rescue UnknownToolError, InvalidArgumentsError => e
        [CLI::STATUS_UNKNOWN_ERROR, failure(tool_name, e)]
      rescue Errors::GeneralError, FontOperations::Error => e
        error = ToolError.new(Mcp.code_for(e), e.message)
        [Mcp.exit_code_for(error.code), failure(tool_name, error)]
      end

      private

      def failure_from_result(tool_name, result)
        error = result["structuredContent"]["error"]
        status = Mcp.exit_code_for(error["code"])
        [status, failure(tool_name, error)]
      end

      def failure(tool_name, error)
        payload = error.respond_to?(:to_payload) ? error.to_payload : error
        { "ok" => false, "tool" => tool_name, "error" => payload }
      end

      def parse_params(params_json)
        text = params_json.to_s.strip
        text = "{}" if text.empty?
        parsed = Canonical.parse(text)
        unless parsed.is_a?(Hash)
          raise InvalidArgumentsError, "--params must be a JSON object"
        end

        parsed
      rescue Fontist::JSON::ParseError => e
        raise InvalidArgumentsError, "Invalid JSON in --params: #{e.message}"
      end
    end
  end
end
