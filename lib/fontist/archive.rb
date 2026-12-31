module Fontist
  # Redistributable font archives (fontist/fontist#375).
  #
  # `fontist archive create` packages the font files of selected formulas
  # into a zip with a manifest (formula key, license URL, file SHA-256s).
  # `fontist archive install` copies those files into the fontist fonts
  # directory, so later installs find them locally without network access.
  module Archive
    class Error < Errors::GeneralError; end

    autoload :Manifest, "#{__dir__}/archive/manifest"
    autoload :FileEntry, "#{__dir__}/archive/manifest"
    autoload :FormulaEntry, "#{__dir__}/archive/manifest"
    autoload :Packer, "#{__dir__}/archive/packer"
    autoload :Installer, "#{__dir__}/archive/installer"
    autoload :StagingLocation, "#{__dir__}/archive/staging_location"

    class << self
      def create(output, *fonts, **options)
        Packer.new(output, fonts, **options).call
      end

      def install(archive_path)
        Installer.new(archive_path).call
      end
    end
  end
end
