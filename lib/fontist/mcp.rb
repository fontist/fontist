module Fontist
  # An MCP (Model Context Protocol) server and tool client exposing
  # deterministic, non-interactive font workflows to agents: formula search,
  # installation with explicit license consent and policy, validation,
  # subsetting and variable-font instancing.
  module Mcp
    class Error < Errors::GeneralError; end

    # A tool-level failure with a stable machine-readable code. Reported to
    # MCP clients inside a CallToolResult with isError=true.
    class ToolError < Error
      attr_reader :code, :details

      def initialize(code, message, details: nil)
        @code = code.to_s
        @details = details
        super(message)
      end

      def to_payload
        payload = { "code" => code, "message" => message }
        payload["details"] = details if details
        payload
      end
    end

    class UnknownToolError < ToolError
      def initialize(name)
        super("unknown_tool",
              "Unknown tool '#{name}'. Available tools: " \
              "#{TOOL_NAMES.join(', ')}.")
      end
    end

    class InvalidArgumentsError < ToolError
      def initialize(message)
        super("invalid_arguments", message)
      end
    end

    # A JSON-RPC protocol error: reported in the response's "error" member.
    class ProtocolError < Error
      attr_reader :code, :data

      def initialize(code, message, data = nil)
        @code = code
        @data = data
        super(message)
      end
    end

    SERVER_NAME = "fontist".freeze
    PROTOCOL_VERSION = "2025-06-18".freeze
    SUPPORTED_PROTOCOL_VERSIONS = Fontist::RactorSupport.deep_freeze(
      %w[2024-11-05 2025-03-26 2025-06-18],
    )
    LICENSE_POLICIES = Fontist::RactorSupport.deep_freeze(%w[any open])
    TOOL_NAMES = Fontist::RactorSupport.deep_freeze(
      %w[search_fonts install_font validate_fonts subset_font instance_font],
    )

    INSTRUCTIONS = <<~TEXT.freeze
      Fontist manages openly-licensed fonts from formulas. All tools are
      non-interactive. Use search_fonts to find a family and its license,
      then install_font; installing a formula that requires license
      acceptance fails with code "license_required" until the call passes
      accept_licenses: true. The server's license policy ("any" or "open")
      further restricts installs. validate_fonts checks font files,
      subset_font and instance_font write derived font files with Fontisan.
    TEXT

    class << self
      # Stable error code for a Fontist failure.
      # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/MethodLength
      def code_for(exception)
        case exception
        when ToolError then exception.code
        when Errors::LicensingError, Errors::TranscodeLicenseNotAcceptedError
          "license_required"
        when Errors::LicenseNotAvailableError then "license_not_available"
        when Errors::FormulaNotFoundError then "formula_not_found"
        when Errors::UnsupportedFontError then "unsupported_font"
        when Errors::MissingFontError then "missing_font"
        when Errors::ManualFontError then "manual_font"
        when Errors::PlatformMismatchError then "platform_mismatch"
        when Errors::SizeLimitError then "size_limit"
        when Errors::SourceNotFoundError then "source_not_found"
        when Errors::InstanceError then "instance_failed"
        when Errors::UnsupportedTranscodeError then "unsupported_format"
        else "operation_failed"
        end
      end

      # CLI exit code for a stable tool error code. Reuses the existing
      # fontist CLI statuses so scripts can treat both surfaces alike.
      # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/MethodLength
      def exit_code_for(code)
        case code.to_s
        when "license_required", "license_denied", "license_policy_denied"
          CLI::STATUS_LICENSING_ERROR
        when "formula_not_found", "license_not_available"
          CLI::STATUS_FORMULA_NOT_FOUND
        when "missing_font"
          CLI::STATUS_MISSING_FONT_ERROR
        when "unsupported_font", "unsupported_format"
          CLI::STATUS_NON_SUPPORTED_FONT_ERROR
        when "manual_font"
          CLI::STATUS_MANUAL_FONT_ERROR
        when "size_limit"
          CLI::STATUS_SIZE_LIMIT_ERROR
        else
          CLI::STATUS_UNKNOWN_ERROR
        end
      end
    end

    autoload :Canonical, "#{__dir__}/mcp/canonical"
    autoload :Schema, "#{__dir__}/mcp/schema"
    autoload :Tool, "#{__dir__}/mcp/tool"
    autoload :Toolset, "#{__dir__}/mcp/toolset"
    autoload :Protocol, "#{__dir__}/mcp/protocol"
    autoload :Server, "#{__dir__}/mcp/server"
    autoload :Runner, "#{__dir__}/mcp/runner"
    autoload :SearchFonts, "#{__dir__}/mcp/tools/search_fonts"
    autoload :InstallFont, "#{__dir__}/mcp/tools/install_font"
    autoload :ValidateFonts, "#{__dir__}/mcp/tools/validate_fonts"
    autoload :SubsetFont, "#{__dir__}/mcp/tools/subset_font"
    autoload :InstanceFont, "#{__dir__}/mcp/tools/instance_font"
  end
end
