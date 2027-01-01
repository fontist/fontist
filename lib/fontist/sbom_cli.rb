# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "fileutils"
module Fontist
  class SbomCLI < Thor
    include CLI::ClassOptions

    desc "write FONT...", "Write an SBOM for fonts/formulas"
    long_desc <<-LONGDESC
      Emits a CycloneDX 1.7 or SPDX 3.0.1 SBOM for the resolved fonts.
      Formats: cyclonedx-json, cyclonedx-xml, spdx-json, spdx-xml.
    LONGDESC
    option :format, type: :string, default: "cyclonedx-json",
                    desc: "SBOM format: cyclonedx-json, cyclonedx-xml, " \
                          "spdx-json, spdx-xml"
    option :output, type: :string, desc: "Output file (default stdout)"
    option :lockfile, type: :string,
                      desc: "Read fonts from an existing lockfile"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Select whole formulas instead of matching font " \
                           "families"
    option :installed, type: :boolean,
                       desc: "Use installed font files for OS/2 fsType and " \
                             "file SHA-256"
    def write(*fonts)
      handle_class_options(options)
      lockfile = build_lockfile(fonts)
      content = Fontist::Sbom.generate(lockfile, format: options[:format])
      if options[:output]
        FileUtils.mkdir_p(File.dirname(File.expand_path(options[:output])))
        File.write(options[:output], content)
        Fontist.ui.success("SBOM written to #{options[:output]}")
      else
        $stdout.write(content)
      end
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_sbom_error(e)
    end

    private

    def build_lockfile(fonts)
      if options[:lockfile]
        Fontist::Lockfile.from_file(options[:lockfile])
      else
        Fontist::Lockfile.build(
          fonts,
          formulas: options[:formula],
          installed: options[:installed],
        )
      end
    end

    def handle_sbom_error(exception)
      status, = CLI::ERROR_TO_STATUS[exception.class]
      Fontist.ui.error(exception.message)
      status || CLI::STATUS_UNKNOWN_ERROR
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
