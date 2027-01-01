module Fontist
  module Mcp
    class Protocol
      JSONRPC = "2.0".freeze
      PARSE_ERROR = -32_700
      INVALID_REQUEST = -32_600
      METHOD_NOT_FOUND = -32_601
      INVALID_PARAMS = -32_602
      INTERNAL_ERROR = -32_603

      def initialize(toolset)
        @toolset = toolset
      end

      # Parse one JSON line and return the response Hash, or nil for
      # notifications and responses.
      def handle_line(line)
        message = Canonical.parse(line)
        handle_message(message)
      rescue Fontist::JSON::ParseError
        error_response(nil, PARSE_ERROR, "Parse error")
      end

      def handle_message(message)
        unless valid_envelope?(message)
          return error_response(id_of(message), INVALID_REQUEST,
                                "Invalid Request")
        end

        return nil unless message.key?("id")

        dispatch_response(message["id"], message["method"], message["params"])
      end

      private

      def valid_envelope?(message)
        message.is_a?(Hash) &&
          message["jsonrpc"] == JSONRPC &&
          message["method"].is_a?(String)
      end

      def id_of(message)
        message["id"] if message.is_a?(Hash)
      end

      def dispatch_response(id, method, params)
        success_response(id, dispatch(method, params))
      rescue ProtocolError => e
        error_response(id, e.code, e.message, e.data)
      rescue StandardError => e
        error_response(id, INTERNAL_ERROR, e.message)
      end

      def dispatch(method, params)
        case method
        when "initialize" then initialize_result(params)
        when "ping" then {}
        when "tools/list" then { "tools" => @toolset.descriptors }
        when "tools/call" then call_tool(params)
        else
          raise ProtocolError.new(METHOD_NOT_FOUND,
                                  "Method not found: #{method}")
        end
      end

      # rubocop:disable-next Metrics/MethodLength
      def initialize_result(params)
        params = {} if params.nil?
        unless params.is_a?(Hash)
          raise ProtocolError.new(INVALID_PARAMS, "params must be an object")
        end

        requested = params["protocolVersion"]
        unless requested.nil? || requested.is_a?(String)
          raise ProtocolError.new(INVALID_PARAMS,
                                  "protocolVersion must be a string")
        end

        {
          "protocolVersion" => negotiated_version(requested),
          "capabilities" => { "tools" => { "listChanged" => false } },
          "serverInfo" => {
            "name" => SERVER_NAME,
            "title" => "Fontist",
            "version" => Fontist::VERSION,
          },
          "instructions" => INSTRUCTIONS,
        }
      end

      def negotiated_version(requested)
        return PROTOCOL_VERSION unless requested
        return requested if SUPPORTED_PROTOCOL_VERSIONS.include?(requested)

        PROTOCOL_VERSION
      end

      # rubocop:disable-next Metrics/MethodLength
      def call_tool(params)
        unless params.is_a?(Hash)
          raise ProtocolError.new(INVALID_PARAMS, "params must be an object")
        end

        name = params["name"]
        unless name.is_a?(String)
          raise ProtocolError.new(INVALID_PARAMS, "name must be a string")
        end

        arguments = params.key?("arguments") ? params["arguments"] : {}
        begin
          @toolset.call(name, arguments)
        rescue UnknownToolError, InvalidArgumentsError => e
          raise ProtocolError.new(INVALID_PARAMS, e.message,
                                  { "code" => e.code })
        end
      end

      def success_response(id, result)
        { "jsonrpc" => JSONRPC, "id" => id, "result" => result }
      end

      def error_response(id, code, message, data = nil)
        error = { "code" => code, "message" => message }
        error["data"] = data if data
        { "jsonrpc" => JSONRPC, "id" => id, "error" => error }
      end
    end
  end
end
