module Fontist
  module Mcp
    # Subsets a font file to the glyphs of the given characters using
    # Fontisan's web subset profile. Writes the subset next to the source
    # by default; output is deterministic for the same input font and
    # character set.
    class SubsetFont < Tool
      tool_name "subset_font"
      tool_description(
        "Keep only the glyphs for the requested unicodes or text in a font " \
        "file (Fontisan web subset). Writes an sfnt subset font and returns " \
        "its path, byte size and SHA-256.",
      )
      hints(
        "readOnlyHint" => false,
        "destructiveHint" => false,
        "idempotentHint" => true,
        "openWorldHint" => false,
      )
      schema(
        "type" => "object",
        "properties" => {
          "source" => {
            "type" => "string",
            "minLength" => 1,
            "description" => "Source font file to subset",
          },
          "unicodes" => {
            "type" => "string",
            "description" => "Codepoints to keep, e.g. " \
                             "\"U+0020-007E,U+00E9\"",
          },
          "text" => {
            "type" => "string",
            "description" => "Characters whose glyphs to keep",
          },
          "output" => {
            "type" => "string",
            "description" => "Output file (default: SOURCE with -subset " \
                             "before the extension)",
          },
        },
        "required" => ["source"],
        "additionalProperties" => false,
      )

      # rubocop:disable-next Metrics/MethodLength
      def perform(arguments)
        source = arguments.fetch("source")
        unicodes = arguments["unicodes"]
        text = arguments["text"]
        validate_characters!(unicodes, text)
        output = arguments["output"] || default_output(source)
        ensure_distinct_outputs!(source, output)
        FontOperations::Subset.call(source, output, unicodes: unicodes,
                                                    text: text)
        {
          "source" => File.expand_path(source),
          "output" => File.expand_path(output),
          "bytes" => File.size(output),
          "sha256" => file_digest(output),
        }
      end

      private

      def validate_characters!(unicodes, text)
        codepoints = begin
          FontOperations::Subset.parse_unicodes(unicodes) +
            text.to_s.codepoints
        rescue FontOperations::Error => e
          raise InvalidArgumentsError, e.message
        end
        return unless codepoints.empty?

        raise InvalidArgumentsError, "either 'unicodes' or 'text' is required"
      end

      def default_output(source)
        dir = File.dirname(source)
        ext = File.extname(source)
        base = File.basename(source, ext)
        File.join(dir, "#{base}-subset#{ext}")
      end
    end
  end
end
