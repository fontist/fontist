module Fontist
  class ArchiveCLI < Thor
    include CLI::ClassOptions

    desc "create OUTPUT FONT...",
         "Pack fonts into a redistributable archive"
    option :formula, type: :boolean, aliases: :F,
                     desc: "Pack whole formulas instead of matching font families"
    option :accept_all_licenses, type: :boolean,
                                 aliases: ["--confirm-license", :a],
                                 desc: "Accept all license agreements"
    option :no_progress, type: :boolean, aliases: :p,
                         desc: "Hide download progress"
    option :format, type: :string,
                    desc: "Font format to pack (converts via Fontisan when needed)"
    option :fallback_to_original, type: :boolean,
                                  desc: "Install the original format if conversion fails"
    def create(output, *fonts)
      handle_class_options(options)
      confirmation = options[:accept_all_licenses] ? "yes" : "no"
      Fontist::Archive::Packer.new(
        output, fonts,
        formula: options[:formula],
        confirmation: confirmation,
        no_progress: options[:no_progress],
        format_spec: FormatSpec.from_options(options),
      ).call
      Fontist.ui.success("Archive written to #{output}")
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_archive_error(e)
    end

    desc "install ARCHIVE", "Install the fonts packed in an archive"
    def install(archive)
      handle_class_options(options)
      paths = Fontist::Archive::Installer.new(archive).call
      Fontist.ui.success("Installed #{paths.size} font file(s) from #{archive}:")
      paths.each { |path| Fontist.ui.say("- #{path}") }
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_archive_error(e)
    end

    desc "list ARCHIVE", "List the formulas and files in an archive"
    def list(archive)
      handle_class_options(options)
      manifest = Fontist::Archive::Manifest.read(archive)
      manifest.formulas.each do |formula|
        Fontist.ui.say("#{formula.key} (#{formula.name})")
        formula.files.each do |file|
          Fontist.ui.say("  #{file.path} (#{file.size} bytes)")
        end
      end
      CLI::STATUS_SUCCESS
    rescue Fontist::Errors::GeneralError => e
      handle_archive_error(e)
    end

    private

    def handle_archive_error(exception)
      status, mode, message = CLI::ERROR_TO_STATUS[exception.class]
      text = if message && mode == :overwrite
               message
             elsif message
               "#{exception.message} #{message}"
             else
               exception.message
             end
      Fontist.ui.error(text)
      status || CLI::STATUS_UNKNOWN_ERROR
    end
  end
end
