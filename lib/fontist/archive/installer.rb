require "digest"
require "fileutils"
require "omnizip"

module Fontist
  module Archive
    # Installs the font files of an archive into the fontist fonts
    # directory after checking the manifest and every file's SHA-256.
    class Installer
      def initialize(archive_path)
        @archive_path = archive_path.to_s
      end

      def call
        Fontist::RactorSupport.assert_main_ractor!("Fontist archive installation")
        manifest = Manifest.read(@archive_path)
        installed = []
        Omnizip::Archive.open(@archive_path) do |archive|
          manifest.formulas.each do |formula|
            formula.files.each do |file|
              installed << install_file(archive, formula, file)
            end
          end
        end
        update_index
        installed
      end

      private

      def install_file(archive, formula, file)
        data = archive.read(file.path)
        raise Error, "Archive entry missing: #{file.path}" unless data

        verify_checksum!(file, data)
        target = target_path(formula, file)
        FileUtils.mkdir_p(target.dirname)
        File.binwrite(target, data)
        target.to_s
      end

      def verify_checksum!(file, data)
        return unless file.sha256

        actual = Digest::SHA256.hexdigest(data)
        return if actual == file.sha256

        raise Error,
              "Checksum mismatch for #{file.path}: got #{actual}, " \
              "expected #{file.sha256}."
      end

      def target_path(formula, file)
        relative = Manifest.file_target(formula, file)
        raise Error, "Unsafe archive entry path: #{file.path}" unless relative

        Fontist.fonts_path.join(formula.key, relative)
      end

      def update_index
        SystemFont.reset_fontist_font_paths_cache
        Indexes::FontistIndex.instance.rebuild
      end
    end
  end
end
