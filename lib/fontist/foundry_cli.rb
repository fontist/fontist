require "fileutils"

# The CLI methods are linear option dispatch; structural metrics do not apply.
# rubocop:disable-next Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
module Fontist
  class FoundryCLI < Thor
    include CLI::ClassOptions

    desc "keygen", "Generate a foundry signing key pair"
    option :algorithm, type: :string, default: "ed25519",
                       desc: "Signing algorithm: ed25519 (default), " \
                             "rsa-sha256 or ecdsa-sha256"
    option :output, type: :string, default: "keys",
                    desc: "Directory for foundry-signing-key.pem and " \
                          "foundry-public-key.pem"
    def keygen
      handle_class_options(options)
      keys = Fontist::Foundry::Signer.generate(
        algorithm: options[:algorithm],
      )
      dir = options[:output]
      private_path = File.join(dir, "foundry-signing-key.pem")
      public_path = File.join(dir, "foundry-public-key.pem")
      if File.exist?(private_path) || File.exist?(public_path)
        return foundry_error(
          "Key files already exist in #{dir}; refusing to overwrite them.",
        )
      end

      FileUtils.mkdir_p(dir)
      File.write(private_path, keys.private_key_pem)
      File.chmod(0o600, private_path) unless Gem.win_platform?
      File.write(public_path, keys.public_key_pem)
      Fontist.ui.success("Signing key: #{private_path}")
      Fontist.ui.success("Public key:  #{public_path}")
      Fontist.ui.say("Key id: #{keys.key_id} (#{keys.algorithm})")
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      foundry_error(e.message)
    end

    desc "build [SOURCE]",
         "Build a signed, checksummed foundry package from SOURCE"
    option :output, type: :string, default: "dist",
                    desc: "Output package directory (must be empty or absent)"
    option :signing_key, type: :string,
                         desc: "Private signing key file (PEM)"
    option :key_id, type: :string,
                    desc: "Key id recorded in the manifest " \
                          "(default: public key fingerprint)"
    def build(source = ".")
      handle_class_options(options)
      key_path = options[:signing_key] || ENV.fetch("FOUNDRY_SIGNING_KEY_FILE",
                                                    nil)
      if key_path.to_s.empty?
        return foundry_error("Please specify --signing-key PATH.")
      end

      manifest = Fontist::Foundry.build(
        source,
        output_dir: options[:output],
        signing_key: key_path,
        key_id: options[:key_id],
      )
      Fontist.ui.success(
        "Built #{manifest.name} #{manifest.version} in #{options[:output]}",
      )
      Fontist.ui.say("Formulas: #{manifest.formula_keys.join(', ')}")
      Fontist.ui.say(
        "Key id: #{manifest.key_id} (#{manifest.signature_algorithm})",
      )
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      foundry_error(e.message)
    end

    desc "verify PACKAGE_DIR",
         "Verify a foundry package's signature, checksums and license delivery"
    option :public_key, type: :string,
                        desc: "Pinned public key file or PEM content " \
                              "(default: FONTIST_FOUNDRY_PUBLIC_KEY)"
    def verify(package_dir)
      handle_class_options(options)
      key = options[:public_key] || ENV.fetch("FONTIST_FOUNDRY_PUBLIC_KEY", nil)
      if key.to_s.empty?
        return foundry_error("Please specify --public-key PATH.")
      end

      result = Fontist::Foundry.verify(package_dir, public_key: key)
      unless result.success?
        result.errors.each { |message| Fontist.ui.error(message) }
        return CLI::STATUS_UNKNOWN_ERROR
      end

      manifest = result.manifest
      Fontist.ui.success(
        "Verified #{manifest.name} #{manifest.version}: signature, " \
        "#{result.file_status.size} file checksum(s), license terms and " \
        "attribution.",
      )
      Fontist.ui.say(
        "Key id: #{manifest.key_id} (#{manifest.signature_algorithm})",
      )
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      foundry_error(e.message)
    end

    desc "publish PACKAGE_DIR",
         "Publish a verified package to a private distribution repository"
    option :repo, type: :string, desc: "Distribution repository URL"
    option :branch, type: :string,
                    desc: "Distribution branch (default: repository default)"
    option :public_key, type: :string,
                        desc: "Pinned public key file or PEM content " \
                              "(default: FONTIST_FOUNDRY_PUBLIC_KEY)"
    option :token_env, type: :string,
                       desc: "Environment variable holding the repository token"
    option :token_user, type: :string, default: "x-access-token",
                        desc: "Git basic-auth username for the token"
    option :message, type: :string, desc: "Commit message"
    def publish(package_dir)
      handle_class_options(options)
      key = options[:public_key] || ENV.fetch("FONTIST_FOUNDRY_PUBLIC_KEY", nil)
      if key.to_s.empty?
        return foundry_error("Please specify --public-key PATH.")
      end
      if options[:repo].to_s.empty?
        return foundry_error("Please specify --repo URL.")
      end

      result = Fontist::Foundry::Publisher.new(
        package_dir,
        repo: options[:repo],
        public_key: key,
        branch: options[:branch],
        token_env: options[:token_env],
        token_user: options[:token_user],
        message: options[:message],
      ).call
      if result.changed
        Fontist.ui.success(
          "Published to #{result.repository} (#{result.branch}) at " \
          "#{result.commit}",
        )
      else
        Fontist.ui.success(
          "Package already up to date in #{result.repository} " \
          "(#{result.branch}) at #{result.commit}",
        )
      end
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      foundry_error(e.message)
    end

    desc "ci-template",
         "Print a GitHub Actions workflow that builds and publishes the " \
         "foundry package"
    option :output, type: :string,
                    desc: "Write the workflow to PATH instead of stdout"
    option :force, type: :boolean, default: false,
                   desc: "Overwrite an existing --output file"
    def ci_template
      handle_class_options(options)
      content = Fontist::Foundry::CliTemplate.render
      output = options[:output]
      if output.to_s.empty?
        Fontist.ui.say(content.chomp)
      else
        if File.exist?(output) && !options[:force]
          return foundry_error(
            "#{output} already exists; use --force to overwrite it.",
          )
        end

        FileUtils.mkdir_p(File.dirname(output))
        File.write(output, content)
        Fontist.ui.success("Workflow template written to #{output}")
      end
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      foundry_error(e.message)
    end

    desc "setup NAME URL",
         "Install and verify a foundry package from a private repository"
    option :public_key, type: :string,
                        desc: "Pinned public key file or PEM content " \
                              "(default: FONTIST_FOUNDRY_PUBLIC_KEY)"
    option :token_env, type: :string,
                       desc: "Environment variable holding the repository token"
    option :token_user, type: :string, default: "x-access-token",
                        desc: "Git basic-auth username for the token"
    def setup(name, url)
      handle_class_options(options)
      key = options[:public_key] || ENV.fetch("FONTIST_FOUNDRY_PUBLIC_KEY", nil)
      if key.to_s.empty?
        return foundry_error("Please specify --public-key PATH.")
      end

      result = Fontist::Foundry::Installer.new.setup(
        name,
        url,
        public_key: key,
        token_env: options[:token_env],
        token_user: options[:token_user],
      )
      manifest = result.manifest
      Fontist.ui.success(
        "Foundry '#{name}' #{manifest.version} installed and verified " \
        "(signature, checksums, license terms and attribution).",
      )
      Fontist.ui.say("Formulas: #{manifest.formula_keys.join(', ')}")
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_foundry_error(e)
    end

    desc "update NAME", "Update a registered foundry package"
    option :token_env, type: :string,
                       desc: "Override the recorded token environment variable"
    def update(name)
      handle_class_options(options)
      result = Fontist::Foundry::Installer.new.update(
        name,
        token_env: options[:token_env],
      )
      Fontist.ui.success(
        "Foundry '#{name}' updated to #{result.manifest.version} and verified.",
      )
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_foundry_error(e)
    end

    desc "remove NAME", "Remove a registered foundry and its formula repository"
    def remove(name)
      handle_class_options(options)
      record = Fontist::Foundry::Installer.new.remove(name)
      Fontist.ui.success("Foundry '#{record.name}' removed.")
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_foundry_error(e)
    end

    desc "audit [NAME]",
         "Audit registered foundries and report verification, licenses and " \
         "attribution"
    option :format, type: :string, default: "text",
                    enum: %w[text json],
                    desc: "Output format: text (default) or json"
    option :output, type: :string,
                    desc: "Write the audit report to PATH instead of stdout"
    def audit(name = nil)
      handle_class_options(options)
      report = Fontist::Foundry.audit(name)
      content = if options[:format] == "json"
                  Fontist::JSON.pretty(report.to_hash)
                else
                  audit_text(report)
                end
      if options[:output]
        FileUtils.mkdir_p(File.dirname(File.expand_path(options[:output])))
        File.write(options[:output],
                   content.end_with?("\n") ? content : "#{content}\n")
        Fontist.ui.success("Audit report written to #{options[:output]}")
      else
        Fontist.ui.say(content)
      end
      report.verified ? CLI::STATUS_SUCCESS : CLI::STATUS_UNKNOWN_ERROR
    rescue Fontist::Errors::GeneralError => e
      handle_foundry_error(e)
    end

    private

    def handle_foundry_error(exception)
      Fontist.ui.error(exception.message)
      if exception.is_a?(Fontist::Errors::RepoNotFoundError)
        CLI::STATUS_REPO_NOT_FOUND
      else
        CLI::STATUS_UNKNOWN_ERROR
      end
    end

    def foundry_error(message)
      Fontist.ui.error(message)
      CLI::STATUS_UNKNOWN_ERROR
    end

    def audit_text(report)
      lines = [
        "Foundry audit #{report.generated_at} " \
        "(fontist #{report.fontist_version})",
        "Verified: #{report.verified}",
      ]
      if report.foundries.empty?
        lines << "No foundries registered."
        return lines.join("\n")
      end

      report.foundries.each do |foundry|
        lines.concat(audit_foundry_text(foundry))
      end
      lines.join("\n")
    end

    def audit_foundry_text(foundry)
      lines = [
        "",
        "Foundry: #{foundry.name} #{foundry.version} (#{foundry.url})",
        "  Repository: #{foundry.repository_path}",
        "  Verified: #{foundry.verified} " \
        "(signature=#{foundry.signature_verified}, " \
        "checksums=#{foundry.checksums_verified})",
        "  Manifest SHA-256: #{foundry.manifest_sha256}",
        "  Key id: #{foundry.key_id} (#{foundry.public_key_fingerprint})",
        "  Attribution: #{foundry.attribution_markdown_path}",
        "  License terms: #{foundry.license_terms_dir}",
      ]
      foundry.errors.each { |message| lines << "  ERROR: #{message}" }
      foundry.formulas.each do |formula|
        lines.concat(audit_formula_text(formula))
      end
      lines << "  Files: #{foundry.files.size} " \
               "(#{foundry.files.count(&:verified)} verified)"
      lines
    end

    def audit_formula_text(formula)
      lines = [
        "  Formula: #{formula.name} (#{formula.key}) — " \
        "#{formula.license_label}",
        "    License terms: " \
        "#{formula.license_terms_path || '(see license URL)'} " \
        "(delivered=#{formula.license_terms_delivered})",
        "    Installed: " \
        "#{formula.installed ? formula.installed_files.size : 0} file(s)",
      ]
      lines << "    Attribution: #{formula.attribution}" if formula.attribution
      lines
    end
  end
end
