module Fontist
  module Mcp
    # Base class for one MCP tool. Subclasses declare a stable name, a
    # description, a JSON Schema for their arguments and annotations, then
    # implement #perform. Runtime validation reads the same schema that
    # tools/list advertises.
    class Tool
      class << self
        def tool_name(value = nil)
          @tool_name = value unless value.nil?
          @tool_name
        end

        def tool_description(value = nil)
          @tool_description = value unless value.nil?
          @tool_description
        end

        def schema(value = nil)
          @schema = value unless value.nil?
          @schema
        end

        def hints(value = nil)
          @hints = value unless value.nil?
          @hints
        end
      end

      def name
        self.class.tool_name
      end

      def description
        self.class.tool_description
      end

      def input_schema
        self.class.schema
      end

      def annotations
        self.class.hints
      end

      def descriptor
        result = {
          "name" => name,
          "description" => description,
          "inputSchema" => input_schema,
        }
        result["annotations"] = annotations if annotations
        result
      end

      def call(arguments)
        Schema.validate!(input_schema, arguments)
        perform(arguments)
      end

      private

      def perform(_arguments)
        raise NotImplementedError, "#{self.class} must implement #perform"
      end

      def ensure_distinct_outputs!(source, output)
        return unless File.expand_path(source) == File.expand_path(output)

        raise InvalidArgumentsError, "output must not overwrite the source font"
      end

      def file_digest(path)
        Digest::SHA256.file(path).hexdigest
      end
    end
  end
end
