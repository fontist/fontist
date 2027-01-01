module Fontist
  module Mcp
    # Deterministic JSON encoding for MCP messages and one-shot output:
    # object keys are sorted recursively and the same payload always
    # encodes to the same bytes.
    module Canonical
      class << self
        # rubocop:disable-next Metrics/CyclomaticComplexity
        def normalize(value)
          case value
          when Hash
            value.map { |key, item| [key.to_s, normalize(item)] }
              .sort_by(&:first).to_h
          when Array then value.map { |item| normalize(item) }
          when Symbol then value.to_s
          else value
          end
        end

        def dump(value)
          Fontist::JSON.dump(normalize(value))
        end

        def pretty(value)
          Fontist::JSON.pretty(normalize(value))
        end

        def parse(text)
          Fontist::JSON.parse(text)
        end
      end
    end
  end
end
