module Fontist
  module Mcp
    # Writes a static instance of a variable font at the requested axis
    # coordinates, validated against the font's own fvar axes.
    class InstanceFont < Tool
      tool_name "instance_font"
      tool_description(
        "Write a static instance of a variable font at the given axis " \
        "coordinates (e.g. {\"wght\": 300} or \"wght=300,wdth=90\"). " \
        "Axes and ranges are validated against the font. Returns the " \
        "output path, byte size and SHA-256.",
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
            "description" => "Source variable font file",
          },
          "coordinates" => {
            "type" => ["object", "string"],
            "additionalProperties" => { "type" => "number" },
            "description" => "Axis tag => value object (e.g. " \
                             "{\"wght\": 300}) or 'wght=300,wdth=90'",
          },
          "output" => {
            "type" => "string",
            "description" => "Output file (default: SOURCE named after " \
                             "the axis values)",
          },
        },
        "required" => ["source", "coordinates"],
        "additionalProperties" => false,
      )

      # rubocop:disable-next Metrics/MethodLength
      def perform(arguments)
        source = arguments.fetch("source")
        coords = coordinates_for(arguments.fetch("coordinates"))
        output = arguments["output"] || default_output(source, coords)
        ensure_distinct_outputs!(source, output)
        FontOperations::Instance.call(source, output, coordinates: coords)
        {
          "source" => File.expand_path(source),
          "output" => File.expand_path(output),
          "coordinates" => coords,
          "bytes" => File.size(output),
          "sha256" => file_digest(output),
        }
      end

      private

      # rubocop:disable-next Metrics/MethodLength
      def coordinates_for(value)
        coords = if value.is_a?(String)
                   FontOperations::Instance.parse(value)
                 else
                   value.to_h do |tag, number|
                     [tag.to_s, normalize_number(number)]
                   end
                 end
        if coords.empty?
          raise InvalidArgumentsError,
                "coordinates must contain at least one axis"
        end

        coords.sort.to_h
      rescue Errors::InstanceError => e
        raise InvalidArgumentsError, e.message
      end

      def normalize_number(value)
        unless value.is_a?(Integer) || value.is_a?(Float)
          raise InvalidArgumentsError, "axis values must be numbers"
        end
        if value.is_a?(Float) && !value.finite?
          raise InvalidArgumentsError, "axis values must be finite numbers"
        end

        Float(value)
      end

      def default_output(source, coords)
        name = FontOperations::Instance.file_name(File.basename(source), coords)
        File.join(File.dirname(source), name)
      end
    end
  end
end
