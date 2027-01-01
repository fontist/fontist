module Fontist
  module Mcp
    # Validates font files with Fontist::Validator. Explicit paths are
    # checked in the order given; without paths the fonts installed in the
    # fontist library are scanned in sorted order. Timing fields are omitted
    # so the output is deterministic.
    class ValidateFonts < Tool
      tool_name "validate_fonts"
      tool_description(
        "Validate font files: structural parse, family/full names, file " \
        "size and mtime. Pass paths, or omit them to validate the fonts " \
        "installed by fontist. Output is deterministic (no timings).",
      )
      hints(
        "readOnlyHint" => true,
        "idempotentHint" => true,
        "openWorldHint" => false,
      )
      schema(
        "type" => "object",
        "properties" => {
          "paths" => {
            "type" => "array",
            "items" => { "type" => "string" },
            "description" => "Font files to validate; omit to validate " \
                             "fonts installed in the fontist library",
          },
        },
        "additionalProperties" => false,
      )

      # rubocop:disable-next Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/PerceivedComplexity
      def perform(arguments)
        explicit = arguments["paths"]
        targets = if explicit.nil? || explicit.empty?
                    installed_font_paths
                  else
                    explicit.map(&:to_s)
                  end
        results = targets.map { |path| validate(path) }
        entries = results.map { |result| result_hash(result) }
        {
          "total" => entries.size,
          "valid" => entries.count { |entry| entry["valid"] },
          "invalid" => entries.count { |entry| !entry["valid"] },
          "results" => entries,
        }
      end

      private

      def validate(path)
        unless File.file?(path)
          return FontValidationResult.new(
            path: path, valid: false,
            error_message: "Font file not found: #{path}",
            file_size: 0, file_mtime: 0, time_taken: 0.0
          )
        end

        Validator.new.validate_single(path)
      end

      def result_hash(result)
        {
          "path" => result.path,
          "valid" => result.valid,
          "family_name" => result.family_name,
          "full_name" => result.full_name,
          "error_message" => result.error_message,
          "file_size" => result.file_size,
          "file_mtime" => result.file_mtime,
        }
      end

      def installed_font_paths
        patterns = Utils.font_file_patterns(
          Fontist.fonts_path.join("**").to_s,
        )
        patterns.flat_map { |pattern| Dir.glob(pattern) }
          .select { |path| File.file?(path) }.sort
      end
    end
  end
end
