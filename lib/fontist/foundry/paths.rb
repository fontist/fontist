# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable-next Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
module Fontist
  module Foundry
    # Relative-path checks shared by package build, verification and
    # publishing. Package paths are always relative POSIX-style paths inside
    # the package directory.
    module Paths
      module_function

      def safe_relative?(path)
        value = path.to_s
        return false if value.empty?
        return false if value.start_with?("/") || value.include?("\\")
        return false if value.match?(/\A[A-Za-z]:/)

        value.split("/").none? do |part|
          part.empty? || part == "." || part == ".."
        end
      end

      def safe_relative!(path)
        unless safe_relative?(path)
          raise Error, "Unsafe relative path: #{path.inspect}"
        end

        path.to_s
      end

      def resolve(base, path)
        safe_relative!(path)
        File.join(base.to_s, path)
      end
    end
  end
end
