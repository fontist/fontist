require "paint"
require "uri"

module Fontist
  module Import
    # Imports formulas from The League of Moveable Type
    # (fontist/fontist#112). Every font in the catalogue is published under
    # the SIL Open Font License; each font page links to its GitHub release
    # archive (or repository archive) and OFL.txt.
    class LomtImporter
      ROOT = "https://www.theleagueofmoveabletype.com/".freeze
      SLUG_PATTERN = /\A[a-z0-9][a-z0-9-]*\z/.freeze
      ARCHIVE_PATTERN = %r{https://github\.com/theleagueof/[^"\\\s<>]+?(?:releases/download/[^"\\\s<>]+?\.zip|archive/(?:master|main)\.zip)}.freeze
      LICENSE_PATTERN = %r{https://github\.com/theleagueof/[^"\\\s<>]+?/blob/[^"\\\s<>]+?/OFL\.txt}.freeze

      def initialize(options = {})
        @output_path = options[:output_path]
        @font_name = options[:font_name]
        @verbose = options[:verbose]
        @import_cache = options[:import_cache]
        @force = options[:force]
        @schema_version = options[:schema_version] || 5
        @success_count = 0
        @failure_count = 0
        @skipped_count = 0
      end

      def call
        Fontist::RactorSupport.assert_main_ractor!("Fontist LOMT import")
        started = Time.now
        slugs = select_slugs(font_slugs)
        if slugs.empty?
          if @font_name
            Fontist.ui.error("No fonts matching '#{@font_name}' found")
          end
          return result(started, no_fonts_found: true)
        end

        slugs.each { |slug| import_slug(slug) }
        result(started)
      end

      private

      def font_slugs
        html = fetch(ROOT)
        html.scan(/href="([^"#]+)"/).flatten
          .select { |href| SLUG_PATTERN.match?(href) }
          .uniq.sort
      end

      def select_slugs(slugs)
        return slugs unless @font_name

        wanted = @font_name.to_s.downcase
        slugs.select { |slug| slug.downcase.include?(wanted) }
      end

      def import_slug(slug)
        page = fetch("#{ROOT}#{slug}")
        archive_url = page[ARCHIVE_PATTERN]
        unless archive_url
          @failure_count += 1
          Fontist.ui.debug("No archive URL found on #{slug} page")
          return
        end

        path = CreateFormula.new(archive_url,
                                 create_formula_options(page[LICENSE_PATTERN])).call
        record_created(path)
      rescue StandardError => e
        @failure_count += 1
        Fontist.ui.debug("LOMT import failed for #{slug}: #{e.message}")
      end

      def create_formula_options(license_url)
        options = {
          formula_dir: formula_dir.to_s,
          keep_existing: !@force,
          schema_version: @schema_version,
          open_license: true,
          spdx_license: "OFL-1.1",
        }
        options[:license_url] = license_url if license_url
        options[:import_cache] = @import_cache if @import_cache
        options[:verbose] = @verbose if @verbose
        options
      end

      def formula_dir
        @formula_dir ||= if @output_path
                           Pathname.new(@output_path).tap do |path|
                             FileUtils.mkdir_p(path)
                           end
                         else
                           Fontist.formulas_path.join("lomt").tap do |path|
                             FileUtils.mkdir_p(path)
                           end
                         end
      end

      def fetch(url)
        URI.parse(url).open(
          "User-Agent" => Utils::UserAgent.random_user_agent,
        ).read
      end

      def record_created(path)
        if (Time.now - File.mtime(path)) < 2
          @success_count += 1
        else
          @skipped_count += 1
        end
      end

      def result(started, no_fonts_found: false)
        {
          successful: @success_count,
          failed: @failure_count,
          skipped: @skipped_count,
          overwritten: 0,
          errors: [],
          duration: Time.now - started,
          no_fonts_found: no_fonts_found,
        }
      end
    end
  end
end
