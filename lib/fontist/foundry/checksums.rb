# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"

module Fontist
  module Foundry
    # SHA256SUMS written beside the signed manifest. It covers every package
    # file, manifest.yaml and manifest.yaml.sig in sha256sum format.
    module Checksums
      module_function

      def write(dir, paths)
        entries = paths.uniq.sort.map do |relative|
          safe = Paths.safe_relative!(relative)
          file = Paths.resolve(dir, safe)
          unless File.file?(file)
            raise Error, "Cannot checksum missing file: #{safe}"
          end

          [::Digest::SHA256.file(file).hexdigest, safe]
        end
        lines = entries.map { |digest, path| "#{digest}  #{path}" }
        content = "#{lines.join("\n")}\n"
        path = File.join(dir.to_s, Manifest::CHECKSUMS_NAME)
        File.write(path, content)
        path
      end

      def read(path)
        raise Error, "Checksum file not found: #{path}" unless File.file?(path)

        entries = {}
        File.read(path).each_line.with_index(1) do |line, index|
          text = line.strip
          next if text.empty? || text.start_with?("#")

          match = text.match(/\A([0-9a-fA-F]{64})[ \t]+\*?(.+)\z/)
          unless match
            raise Error, "Malformed checksum line #{index} in #{path}"
          end

          relative = Paths.safe_relative!(match[2].strip)
          entries[relative] = match[1].downcase
        end
        raise Error, "No checksum entries in #{path}" if entries.empty?

        entries
      end

      def verify!(path, dir)
        entries = read(path)
        entries.each do |relative, digest|
          file = File.join(dir.to_s, relative)
          unless File.file?(file)
            raise Error, "Checksummed file missing: #{relative}"
          end

          actual = ::Digest::SHA256.file(file).hexdigest
          next if actual == digest

          raise Error, "Checksum mismatch for #{relative}: " \
                       "got #{actual}, expected #{digest}"
        end
        entries
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
