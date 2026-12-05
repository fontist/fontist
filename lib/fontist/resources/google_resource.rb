module Fontist
  module Resources
    class GoogleResource
      def initialize(resource, options = {})
        @resource = resource
        @options = options
      end

      def files(source_names)
        cached_paths = download_fonts(source_names)

        cached_paths.map do |path|
          Dir.mktmpdir do |dir|
            FileUtils.cp(path, dir)

            yield File.join(dir, File.basename(path))
          end
        end
      end

      private

      def download_fonts(source_names)
        urls = font_urls(source_names)

        urls.map do |url|
          download(url)
        end
      end

      # A style's source_font may carry the URL's full basename or the
      # 255-byte cut of it that the cache writes; both name the same file.
      def font_urls(source_names)
        wanted = source_names.map { |name| Utils::SafeFilename.truncate(name) }
        @resource.files.select do |url|
          wanted.include?(Utils::SafeFilename.truncate(File.basename(url)))
        end
      end

      def download(url)
        Fontist.ui.say(%(Downloading from #{url}))

        file = Utils::Downloader.download(
          url,
          use_content_length: false,
          progress_bar: !@options[:no_progress],
        )

        file.path
      end
    end
  end
end
