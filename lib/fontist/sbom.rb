# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "git"
require "time"

module Fontist
  # SBOM export for lockfiles in CycloneDX 1.7 and SPDX 3.0.1 formats.
  #
  # All output is deterministic: serial numbers, document identifiers and
  # timestamps derive from the lockfile and the pinned formula repository
  # state, never from the wall clock. Set SOURCE_DATE_EPOCH to pin the
  # timestamp explicitly.
  module Sbom
    FORMATS = RactorSupport.deep_freeze(
      %w[cyclonedx-json cyclonedx-xml spdx-json spdx-xml],
    )

    autoload :CycloneDx, "#{__dir__}/sbom/cyclonedx"
    autoload :CycloneDxXml, "#{__dir__}/sbom/cyclonedx_xml"
    autoload :Spdx, "#{__dir__}/sbom/spdx"
    autoload :SpdxXml, "#{__dir__}/sbom/spdx_xml"

    class << self
      def generate(lockfile_or_path, format:)
        lockfile = coerce_lockfile(lockfile_or_path)
        case format.to_s.strip.downcase
        when "cyclonedx-json" then CycloneDx.json(lockfile)
        when "cyclonedx-xml" then CycloneDxXml.xml(lockfile)
        when "spdx-json" then Spdx.json(lockfile)
        when "spdx-xml" then SpdxXml.xml(lockfile)
        else
          raise Fontist::Errors::ComplianceError,
                "Unknown SBOM format '#{format}'. Supported: " \
                "#{FORMATS.join(', ')}."
        end
      end

      def write(lockfile_or_path, format:, output: nil)
        content = generate(lockfile_or_path, format: format)
        return content unless output

        FileUtils.mkdir_p(File.dirname(File.expand_path(output)))
        File.write(output, content)
        output
      end

      def coerce_lockfile(lockfile_or_path)
        if lockfile_or_path.is_a?(Lockfile)
          lockfile_or_path
        else
          Lockfile.from_file(lockfile_or_path)
        end
      end

      # Canonical digest of the lockfile content used for deterministic
      # serial numbers and document identifiers.
      def fingerprint(lockfile)
        Digest::SHA256.hexdigest(Fontist::JSON.dump(lockfile.to_hash))
      end

      # RFC 4122 shaped UUID derived from a seed (version 5, variant 1).
      def deterministic_uuid(seed)
        hex = Digest::SHA256.hexdigest(seed.to_s)[0, 32].chars
        hex[12] = "5"
        hex[16] = %w[8 9 a b][hex[16].to_i(16) % 4]
        joined = hex.join
        [joined[0, 8], joined[8, 4], joined[12, 4], joined[16, 4],
         joined[20, 12]].join("-")
      end

      # Deterministic timestamp: SOURCE_DATE_EPOCH when set, otherwise the
      # date of the pinned formula repository commit, otherwise the Unix
      # epoch. Never the wall clock.
      def timestamp(lockfile)
        epoch = ENV["SOURCE_DATE_EPOCH"].to_s.strip
        return Time.at(epoch.to_i).utc.iso8601 if epoch.match?(/\A\d+\z/)

        commit_date = formula_repo_commit_time(lockfile.formula_repo_commit)
        return commit_date.utc.iso8601 if commit_date

        "1970-01-01T00:00:00Z"
      end

      def formula_repo_commit_time(commit)
        return nil if commit.to_s.empty?

        repo_path = Fontist.formulas_repo_path
        return nil unless File.exist?(repo_path.join(".git"))

        Git.open(repo_path.to_s).gcommit(commit).date
      rescue StandardError
        nil
      end

      def slug(value)
        text = value.to_s.downcase.gsub(/[^a-z0-9._-]+/, "-").squeeze("-").gsub(
          /\A-+|-+\z/, ""
        )
        text.empty? ? "x" : text
      end

      def mime_type(filename)
        case File.extname(filename.to_s).downcase
        when ".ttf" then "font/ttf"
        when ".otf" then "font/otf"
        when ".ttc", ".otc" then "font/collection"
        when ".woff" then "font/woff"
        when ".woff2" then "font/woff2"
        else "application/octet-stream"
        end
      end
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
