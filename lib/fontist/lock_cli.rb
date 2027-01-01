# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "fileutils"
module Fontist
  class LockCLI < Thor
    include CLI::ClassOptions

    desc "write FONT...", "Write a deterministic font lockfile"
    long_desc <<-LONGDESC
      Resolves FONT names (font families or formula keys) and writes a
      deterministic lockfile pinning the formula repository commit, resource
      URLs, SHA-256 checksums, selected styles/files, license category,
      source provenance, OS/2 fsType bits and RFN flags.
    LONGDESC
    option :output, type: :string, default: "fontist.lock.json",
                    desc: "Lockfile path (JSON, or YAML with .yml/.yaml)"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Select whole formulas instead of matching font " \
                           "families"
    option :installed, type: :boolean,
                       desc: "Use installed font files for OS/2 fsType and " \
                             "file SHA-256"
    option :format, type: :string, enum: ["json", "yaml"],
                    desc: "Lockfile format (default derived from --output)"
    def write(*fonts)
      handle_class_options(options)
      format = options[:format]&.to_sym
      Fontist::Lockfile.write(
        fonts, options[:output],
        formulas: options[:formula],
        installed: options[:installed],
        format: format
      )
      Fontist.ui.success("Lockfile written to #{options[:output]}")
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_lock_error(e)
    end

    desc "verify LOCKFILE", "Verify fonts against a lockfile"
    option :installed, type: :boolean,
                       desc: "Also verify installed files' OS/2 fsType and " \
                             "SHA-256"
    option :ignore_repo_commit, type: :boolean,
                                desc: "Do not compare the pinned formula " \
                                      "repository commit"
    def verify(lockfile)
      handle_class_options(options)
      result = Fontist::Lockfile.verify(
        lockfile,
        installed: options[:installed],
        ignore_repo_commit: options[:ignore_repo_commit],
      )
      if result.ok?
        Fontist.ui.success(result.summary)
        CLI::STATUS_SUCCESS
      else
        result.issues.each { |issue| Fontist.ui.error(issue.message) }
        Fontist.ui.error(result.summary)
        CLI::STATUS_LOCKFILE_MISMATCH
      end
    rescue Fontist::Errors::GeneralError => e
      handle_lock_error(e)
    end

    private

    def handle_lock_error(exception)
      status, = CLI::ERROR_TO_STATUS[exception.class]
      Fontist.ui.error(exception.message)
      status || CLI::STATUS_UNKNOWN_ERROR
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
