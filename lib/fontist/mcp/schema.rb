module Fontist
  module Mcp
    # Validates tool arguments against the JSON Schema a tool advertises in
    # tools/list. The schema is the single source of truth for both the
    # advertised contract and runtime validation.
    module Schema
      class << self
        # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/MethodLength
        def validate!(schema, value, path = "arguments")
          type = schema["type"]
          check_type!(type, value, path) if type
          validate_enum!(schema, value, path) if schema["enum"]
          validate_by_type!(schema, value, path, type)
          value
        end

        private

        # rubocop:disable-next Metrics/CyclomaticComplexity
        def validate_by_type!(schema, value, path, type)
          case value
          when Hash
            validate_object!(schema, value, path) if object_schema?(type)
          when Array
            validate_array!(schema, value, path) if array_schema?(type)
          when String then validate_string!(schema, value, path)
          when Integer, Float then validate_number!(schema, value, path)
          end
        end

        def object_schema?(type)
          types(type).include?("object")
        end

        def array_schema?(type)
          types(type).include?("array")
        end

        def types(type)
          Array(type).map(&:to_s)
        end

        def check_type!(type, value, path)
          return if types(type).any? { |name| type_matches?(name, value) }

          expected = types(type).join(" or ")
          raise InvalidArgumentsError,
                "#{path} must be #{article(expected)} #{expected}, " \
                "got #{describe(value)}"
        end

        # rubocop:disable-next Metrics/CyclomaticComplexity
        def type_matches?(name, value)
          case name
          when "object" then value.is_a?(Hash)
          when "array" then value.is_a?(Array)
          when "string" then value.is_a?(String)
          when "boolean" then [true, false].include?(value)
          when "integer" then value.is_a?(Integer)
          when "number" then value.is_a?(Integer) || value.is_a?(Float)
          when "null" then value.nil?
          else true
          end
        end

        # rubocop:disable-next Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/PerceivedComplexity
        def validate_object!(schema, value, path)
          properties = schema["properties"] || {}
          Array(schema["required"]).each do |key|
            next if value.key?(key)

            raise InvalidArgumentsError, "#{path}.#{key} is required"
          end
          value.each do |key, item|
            key = key.to_s
            validate_property!(schema, properties, key, item, path)
          end
        end

        def validate_property!(schema, properties, key, item, path)
          if properties.key?(key)
            validate!(properties[key], item, "#{path}.#{key}")
          elsif schema["additionalProperties"] == false
            raise InvalidArgumentsError,
                  "#{path} has unknown argument '#{key}'"
          elsif schema["additionalProperties"].is_a?(Hash)
            validate!(schema["additionalProperties"], item, "#{path}.#{key}")
          end
        end

        # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/MethodLength
        def validate_array!(schema, value, path)
          min = schema["minItems"]
          if min && value.size < min
            raise InvalidArgumentsError,
                  "#{path} must have at least #{min} item(s)"
          end
          max = schema["maxItems"]
          if max && value.size > max
            raise InvalidArgumentsError,
                  "#{path} must have at most #{max} item(s)"
          end
          items = schema["items"]
          return unless items.is_a?(Hash)

          value.each_with_index do |item, index|
            validate!(items, item, "#{path}[#{index}]")
          end
        end

        def validate_string!(schema, value, path)
          min = schema["minLength"]
          if min && value.length < min
            raise InvalidArgumentsError,
                  "#{path} must be at least #{min} character(s) long"
          end
          max = schema["maxLength"]
          if max && value.length > max
            raise InvalidArgumentsError,
                  "#{path} must be at most #{max} character(s) long"
          end
        end

        # rubocop:disable-next Metrics/CyclomaticComplexity, Metrics/MethodLength
        def validate_number!(schema, value, path)
          if value.is_a?(Float) && !value.finite?
            raise InvalidArgumentsError, "#{path} must be a finite number"
          end

          min = schema["minimum"]
          if min && value < min
            raise InvalidArgumentsError, "#{path} must be >= #{min}"
          end

          max = schema["maximum"]
          if max && value > max
            raise InvalidArgumentsError, "#{path} must be <= #{max}"
          end
        end

        def validate_enum!(schema, value, path)
          allowed = schema["enum"]
          return if allowed.include?(value)

          raise InvalidArgumentsError,
                "#{path} must be one of: #{allowed.join(', ')}"
        end

        def article(word)
          word.match?(/\A[aeiou]/i) ? "an" : "a"
        end

        def describe(value)
          case value
          when nil then "null"
          when true, false then value.to_s
          else
            klass = value.class.name.downcase.split("::").last
            "#{klass} (#{value.inspect})"
          end
        end
      end
    end
  end
end
