module Fontist
  module Errors
    class GeneralError < StandardError; end

    class BinaryCallError < GeneralError; end

    class FontconfigNotFoundError < GeneralError
      def initialize
        super("Could not find fontconfig.")
      end
    end

    class FontconfigFileNotFoundError < GeneralError
      def initialize
        super("Fontist file could not be found in fontconfig configuration.")
      end
    end

    class FontIndexCorrupted < GeneralError; end

    class FontFileError < GeneralError; end

    # Raised when a font is structurally readable but fails the indexability
    # profile (missing required tables, incomplete name records, etc.).
    # Distinct from FontFileError so callers can tell "we don't recognise this
    # file" apart from "this file is a font but unusable as an index entry".
    class FontIndexabilityValidationError < FontFileError; end

    class FontExtractError < GeneralError; end

    class FontistVersionError < GeneralError; end

    class FontNotFoundError < GeneralError
      attr_reader :parsing_errors

      def initialize(message, parsing_errors: [])
        super(message)
        @parsing_errors = Array(parsing_errors)
      end

      def has_parsing_errors?
        @parsing_errors&.any?
      end
    end

    # for backward compatibility with metanorma,
    # it depends on this exception to automatically download formulas
    class FormulaIndexNotFoundError < GeneralError; end

    class FormulaInvalidError < GeneralError; end

    class FormulaNotFoundError < GeneralError
      def initialize(formula)
        super(<<~MSG.chomp)
          Formula '#{formula}' not found locally nor available in the Fontist formula repository.
          Perhaps it is available at the latest Fontist formula repository.
          You can update the formula repository using the command `fontist update` and try again.
        MSG
      end
    end

    class UnsupportedSchemaVersionError < GeneralError
      def initialize(version)
        super("Unsupported formula schema version: #{version}. " \
              "Supported versions: 4, 5")
      end
    end

    class MainRepoNotFoundError < FormulaIndexNotFoundError; end

    class InvalidConfigAttributeError < GeneralError; end

    class InvalidResourceError < GeneralError; end

    class LicensingError < GeneralError; end

    # Compliance / provenance errors (lockfiles, SBOMs, policies).
    class ComplianceError < GeneralError; end

    class InvalidLockfileError < ComplianceError; end

    class InvalidPolicyError < ComplianceError; end

    # Raised when a compliance policy denies installing a formula.
    class PolicyViolationError < ComplianceError
      attr_reader :evaluation

      def initialize(evaluation)
        @evaluation = evaluation
        super(evaluation.summary_line)
      end
    end

    # No formula for a font matches the requested --license selector.
    class LicenseNotAvailableError < GeneralError
      def initialize(font_name, license, formulas = [])
        available = Array(formulas).map do |formula|
          "#{formula.key} (#{formula.license_label})"
        end
        message = "No formula for '#{font_name}' matches license " \
                  "'#{license}'."
        message += " Available: #{available.join(', ')}." if available.any?
        super(message)
      end
    end

    class ManifestCouldNotBeFoundError < GeneralError; end

    class ManifestCouldNotBeReadError < GeneralError; end

    class MissingAttributeError < GeneralError; end

    class RepoNotFoundError < GeneralError; end

    class RepoCouldNotBeUpdatedError < GeneralError; end

    class SizeLimitError < GeneralError; end

    class TamperedFileError < GeneralError; end

    class TimeoutError < GeneralError; end

    class UnknownFontTypeError < GeneralError; end

    class UnknownArchiveError < GeneralError; end

    class FontError < GeneralError
      attr_reader :font, :style

      def initialize(msg, font = nil, style = nil)
        @font = font
        @style = style

        super(msg)
      end

      def name
        messages = []
        messages << "Font name: '#{@font}'"
        messages << "Style: '#{@style}'" if @style
        messages.join("; ")
      end
    end

    class MissingFontError < FontError
      def initialize(font, style = nil)
        name = prepare_name(font, style)
        msg = "#{name} font is missing, please run `fontist install '#{font}'` to download the font."

        super(msg, font, style)
      end

      private

      def prepare_name(font, style)
        names = []
        names << "'#{font}'"
        names << "'#{style}'" if style
        names.join(" ")
      end
    end

    class ManualFontError < FontError
      def initialize(font, formula)
        msg = "'#{font}' font is missing.\n\n#{formula.instructions}"

        super(msg, font)
      end
    end

    class UnsupportedFontError < FontError
      def initialize(font)
        msg = <<~MSG.chomp
          Font '#{font}' not found locally nor available in the Fontist formula repository.
          Perhaps it is available at the latest Fontist formula repository.
          You can update the formula repository using the command `fontist update` and try again.
        MSG

        super(msg, font)
      end
    end

    class PlatformMismatchError < FontError
      attr_reader :required_platforms, :current_platform

      def initialize(font_name, required_platforms, current_platform)
        @required_platforms = Array(required_platforms)
        @current_platform = current_platform

        msg = build_message(font_name)
        super(msg, font_name)
      end

      private

      def build_message(font_name)
        "Font '#{font_name}' is only available for: #{@required_platforms.join(', ')}. " \
          "Your current platform is: #{@current_platform}. " \
          "This font is licensed exclusively for the specified platform(s) and " \
          "cannot be installed on your system."
      end
    end

    class WindowsFodInstallError < GeneralError
      attr_reader :capability_name

      def initialize(capability_name, stderr_output = nil)
        @capability_name = capability_name
        super(build_message(capability_name, stderr_output))
      end

      private

      def build_message(cap_name, stderr)
        msg = "Failed to install Windows font capability '#{cap_name}'."
        msg += "\n#{stderr}" if stderr && !stderr.strip.empty?
        msg += "\n\nPossible causes:" \
               "\n  - No internet connection (Windows Update required)" \
               "\n  - Insufficient permissions (admin required on Windows 10)" \
               "\n  - WSUS/SCCM policy blocking Features on Demand"
        msg
      end
    end

    class UnsupportedMacOSVersionError < GeneralError
      def initialize(detected_version, available_frameworks)
        super(build_message(detected_version, available_frameworks))
      end

      private

      def build_message(version, frameworks)
        <<~MSG
          Unsupported macOS version: #{version}

          Your macOS version is not supported by any font framework.

          Supported frameworks:
          #{format_frameworks(frameworks)}

          Options:

          1. Override platform (if you know your framework):
             export FONTIST_PLATFORM_OVERRIDE="macos-font<N>"
             Example: export FONTIST_PLATFORM_OVERRIDE="macos-font7"

          2. Install to Fontist library (works with any override):
             fontist install "Font Name" --macos-fonts-location=fontist-library

          Note: Non-macOS-platform-tagged fonts work normally.

          Report issues: https://github.com/fontist/fontist/issues
        MSG
      end

      def format_frameworks(frameworks)
        frameworks.map do |num, meta|
          min = meta["min_macos_version"]
          max = meta["max_macos_version"] || "+"
          "  Font#{num}: #{min}-#{max} (#{meta['description']})"
        end.join("\n")
      end
    end

    # Format not available for font
    class FormatNotAvailableError < GeneralError
      def initialize(font_name, requested_format, available_formats)
        super("Format '#{requested_format}' not available for font " \
              "'#{font_name}'. Available formats: #{available_formats.join(', ')}")
      end
    end

    # Variable axes not supported
    class VariableAxesNotSupportedError < GeneralError
      def initialize(font_name, requested_axes)
        super("Variable axes #{requested_axes.join(', ')} not supported by " \
              "font '#{font_name}'")
      end
    end

    # Variable-font instancing errors
    class InstanceError < GeneralError; end

    # Transcoding errors
    class UnsupportedTranscodeError < GeneralError
      def initialize(source_format, target_format)
        super("Cannot transcode from '#{source_format}' to '#{target_format}'. " \
              "Supported: TTF/OTF to WOFF/WOFF2")
      end
    end

    class TranscodeToolNotFoundError < GeneralError
      def initialize(tool_name)
        super("Transcode tool '#{tool_name}' not found. " \
              "Please install the required package.")
      end
    end

    class SourceNotFoundError < GeneralError
      def initialize(path)
        super("Source font file not found: #{path}")
      end
    end

    class CollectionIndexError < GeneralError
      def initialize(index, max_index)
        super("Collection index #{index} out of range. " \
              "Valid range: 0-#{max_index}")
      end
    end

    # License-related transcoding error
    class TranscodeLicenseNotAcceptedError < GeneralError
      def initialize(font_name)
        super("Font '#{font_name}' requires license agreement. " \
              "Transcoding is a form of modification that may not be permitted " \
              "by all licenses. Please accept the license with " \
              "--accept-all-licenses to proceed with transcoding.")
      end
    end
  end
end
