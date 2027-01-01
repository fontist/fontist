# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "fileutils"
module Fontist
  class PolicyCLI < Thor
    include CLI::ClassOptions

    desc "check FONT...", "Check fonts against a compliance policy"
    long_desc <<-LONGDESC
      Evaluates a compliance policy against resolved fonts (or a lockfile) and
      reports violations in text, SARIF 2.1.0 or JUnit XML. Exits 0 when
      compliant and 18 (STATUS_POLICY_VIOLATION) when any font is denied.
    LONGDESC
    option :policy, type: :string,
                    desc: "Policy YAML/JSON file (default FONTIST_POLICY)"
    option :lockfile, type: :string,
                      desc: "Check an existing lockfile instead of resolving " \
                            "fonts"
    option :report, type: :string, default: "text",
                    desc: "Report format: text, sarif, junit"
    option :output, type: :string,
                    desc: "Write the report to PATH (default stdout)"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Select whole formulas instead of matching font " \
                           "families"
    option :installed, type: :boolean,
                       desc: "Use installed font files for OS/2 fsType and " \
                             "include all installed formulas when no FONT " \
                             "is given"
    def check(*fonts)
      handle_class_options(options)
      policy = load_policy
      lockfile = load_lockfile(fonts)
      evaluation = policy.evaluate(lockfile)
      report = Fontist::Policy.render_report(
        evaluation, format: options[:report]
      )
      write_report(report)
      if evaluation.allowed?
        CLI::STATUS_SUCCESS
      else
        Fontist.ui.error(evaluation.summary_line)
        CLI::STATUS_POLICY_VIOLATION
      end
    rescue Fontist::Errors::GeneralError => e
      handle_policy_error(e)
    end

    desc "notice FONT...", "Generate NOTICE and OFL attribution files"
    option :lockfile, type: :string,
                      desc: "Read fonts from an existing lockfile"
    option :output, type: :string,
                    desc: "Write the NOTICE file to PATH"
    option :ofl, type: :string,
                 desc: "Write combined OFL attribution text to PATH"
    option :ofl_dir, type: :string,
                     desc: "Write per-formula OFL attribution files into DIR"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Select whole formulas instead of matching font " \
                           "families"
    option :installed, type: :boolean,
                       desc: "Use installed font files for OS/2 fsType"
    def notice(*fonts)
      handle_class_options(options)
      lockfile = load_lockfile(fonts)
      if options[:output] || options[:ofl] || options[:ofl_dir]
        written = Fontist::Notice.write(
          lockfile,
          output: options[:output],
          ofl: options[:ofl],
          ofl_dir: options[:ofl_dir],
        )
        written.each { |path| Fontist.ui.success("Written #{path}") }
      else
        $stdout.write(Fontist::Notice.notice(lockfile))
      end
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_policy_error(e)
    end

    private

    def load_policy
      path = options[:policy].to_s.strip
      path = ENV["FONTIST_POLICY"].to_s.strip if path.empty?
      if path.empty?
        raise Fontist::Errors::InvalidPolicyError,
              "A policy file is required (--policy FILE or FONTIST_POLICY)."
      end

      Fontist::Policy.from_file(path)
    end

    def load_lockfile(fonts)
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

    def write_report(report)
      if options[:output]
        FileUtils.mkdir_p(File.dirname(File.expand_path(options[:output])))
        File.write(options[:output], report)
        Fontist.ui.success("Policy report written to #{options[:output]}")
      else
        $stdout.write(report)
      end
    end

    def handle_policy_error(exception)
      status, = CLI::ERROR_TO_STATUS[exception.class]
      Fontist.ui.error(exception.message)
      status || CLI::STATUS_UNKNOWN_ERROR
    end
  end
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
