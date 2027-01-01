# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "fileutils"
require "open3"
require "stringio"
require "tmpdir"

module ComplianceSpecHelper
  COMPLIANCE_FORMULAS = %w[
    acme_serif acme_script proprietary_sans mystery_display installed_sample
  ].freeze

  COMPLIANCE_ENV_KEYS = %w[
    FONTIST_PATH FONTIST_USER_FONTS_PATH FONTIST_SYSTEM_FONTS_PATH
    FONTIST_POLICY SOURCE_DATE_EPOCH
  ].freeze

  def compliance_formula_path(name)
    Fontist.root_path.join("spec", "examples", "compliance", "formulas",
                           "#{name}.yml")
  end

  def compliance_policy_path
    Fontist.root_path.join("spec", "examples", "compliance", "policy.yml")
  end

  # Real-environment sandbox: FONTIST_PATH points at a temporary directory
  # and all caches/context state are reset, no test doubles involved.
  def with_compliance_sandbox(formulas: COMPLIANCE_FORMULAS)
    original_env = COMPLIANCE_ENV_KEYS.to_h { |key| [key, ENV.fetch(key, nil)] }
    Dir.mktmpdir("fontist-compliance") do |dir|
      ENV["FONTIST_PATH"] = dir
      ENV["FONTIST_USER_FONTS_PATH"] = File.join(dir, "user_fonts")
      ENV["FONTIST_SYSTEM_FONTS_PATH"] = File.join(dir, "system_fonts")
      ENV.delete("FONTIST_POLICY")
      ENV.delete("SOURCE_DATE_EPOCH")
      FileUtils.mkdir_p(ENV.fetch("FONTIST_USER_FONTS_PATH", nil))
      FileUtils.mkdir_p(ENV.fetch("FONTIST_SYSTEM_FONTS_PATH", nil))
      reset_compliance_state!
      Fontist.formulas_path = nil
      FileUtils.mkdir_p(Fontist.formulas_path)
      formulas.each do |name|
        FileUtils.cp(compliance_formula_path(name),
                     Fontist.formulas_path.join("#{name}.yml"))
      end
      Fontist::Index.rebuild
      yield dir
    ensure
      original_env.each do |key, value|
        value.nil? ? ENV.delete(key) : ENV[key] = value
      end
      reset_compliance_state!
      Fontist.formulas_path = nil
    end
  end

  def reset_compliance_state!
    Fontist::Global.reset! if defined?(Fontist::Global)
    Fontist::Context.forget! if defined?(Fontist::Context)
    Fontist::Config.reset
    Fontist::Index.reset_cache
    Fontist::SystemIndex.reset_cache
    Fontist::SystemFont.reset_font_paths_cache
    Fontist::SystemFont.disable_find_styles_cache
    Fontist::Indexes::FontistIndex.reset_cache
    Fontist::Indexes::UserIndex.reset_cache
    Fontist::Indexes::SystemIndex.reset_cache
    Fontist::FromFileCache.clear
  end

  def write_compliance_formula(relative_key, yaml)
    path = Fontist.formulas_path.join("#{relative_key}.yml")
    FileUtils.mkdir_p(path.dirname)
    File.write(path, yaml)
    Fontist::FromFileCache.clear
    Fontist::Index.rebuild
    path
  end

  def rewrite_compliance_formula(name, &block)
    path = Fontist.formulas_path.join("#{name}.yml")
    content = File.read(path)
    File.write(path, yield(content))
    Fontist::FromFileCache.clear
    Fontist::Index.rebuild
    path
  end

  def install_compliance_font(formula_key, filename, source_relative)
    destination = Fontist.fonts_path.join(formula_key, filename)
    FileUtils.mkdir_p(destination.dirname)
    FileUtils.cp(Fontist.root_path.join(source_relative), destination)
    destination
  end

  def init_compliance_formula_repo
    repo_dir = Fontist.formulas_repo_path
    FileUtils.mkdir_p(repo_dir)
    run_compliance_git(repo_dir, "init", "-q")
    run_compliance_git(repo_dir, "add", "Formulas")
    run_compliance_git(repo_dir, "commit", "-q", "-m", "formulas fixture")
    run_compliance_git(repo_dir, "rev-parse", "HEAD").strip
  end

  def commit_compliance_formula_repo(message)
    repo_dir = Fontist.formulas_repo_path
    run_compliance_git(repo_dir, "add", "Formulas")
    run_compliance_git(repo_dir, "commit", "-q", "-m", message)
    run_compliance_git(repo_dir, "rev-parse", "HEAD").strip
  end

  def run_compliance_git(repo_dir, *args)
    identity = project_git_identity
    command = ["git", "-C", repo_dir.to_s]
    if identity
      command += ["-c", "user.name=#{identity[0]}",
                  "-c", "user.email=#{identity[1]}"]
    end
    stdout, stderr, status = Open3.capture3(*command, *args)
    unless status.success?
      raise "git #{args.join(' ')} failed: #{stderr}"
    end

    stdout
  end

  def project_git_identity
    root = Fontist.root_path.to_s
    name, name_status = Open3.capture2("git", "-C", root, "log", "-1",
                                       "--format=%an")
    email, email_status = Open3.capture2("git", "-C", root, "log", "-1",
                                         "--format=%ae")
    return nil unless name_status.success? && email_status.success?

    [name.strip, email.strip]
  rescue StandardError
    nil
  end

  def run_fontist_cli(*args)
    out = StringIO.new
    err = StringIO.new
    original_stdout = $stdout
    original_stderr = $stderr
    $stdout = out
    $stderr = err
    status = Fontist::CLI.start(args.map(&:to_s), exit_on_failure: false)
    [status, out.string, err.string]
  ensure
    $stdout = original_stdout
    $stderr = original_stderr
  end
end

RSpec.configure do |config|
  config.include ComplianceSpecHelper
end

# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
