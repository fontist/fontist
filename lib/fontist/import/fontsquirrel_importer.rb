require "paint"
require "uri"

module Fontist
  module Import
    # Imports formulas from FontSquirrel (fontist/fontist#110).
    #
    # The FontSquirrel API lists families and their classification, but not
    # their license; the HTML pages are behind a bot challenge. The importer
    # therefore downloads each family archive and only imports it when its
    # embedded license file is recognized as an open license (default
    # `license: "open"`). `license: "any"` imports every selected family.
    class FontsquirrelImporter
      API_ROOT = "https://www.fontsquirrel.com/api".freeze
      DOWNLOAD_ROOT = "https://www.fontsquirrel.com/fonts/download/".freeze
      LICENSE_FILE_PATTERN = /\A(?:ofl|licen[sc]e|copying|readme)/i.freeze

      def initialize(options = {})
        @output_path = options[:output_path]
        @font_name = options[:font_name]
        @classification = options[:classification]
        @verbose = options[:verbose]
        @import_cache = options[:import_cache]
        @force = options[:force]
        @schema_version = options[:schema_version] || 5
        @license = (options[:license] || "open").to_s.downcase
        @success_count = 0
        @failure_count = 0
        @skipped_count = 0
      end

      def call
        Fontist::RactorSupport.assert_main_ractor!("Fontist FontSquirrel import")
        started = Time.now
        families = filter_families(font_list)
        if families.empty?
          Fontist.ui.error("No fonts matching the filters found")
          return result(started, no_fonts_found: true)
        end

        families.each { |family| import_family(family) }
        result(started)
      end

      private

      def font_list
        data = Fontist::JSON.parse(fetch("#{API_ROOT}/fontlist/all"))
        data.is_a?(Array) ? data : []
      end

      def filter_families(families)
        list = families
        if @font_name
          wanted = @font_name.to_s.downcase
          list = list.select do |family|
            family["family_name"].to_s.downcase.include?(wanted) ||
              family["family_urlname"].to_s.downcase.include?(wanted)
          end
        end
        if @classification
          wanted = normalize_classification(@classification)
          list = list.select do |family|
            normalize_classification(family["classification"]) == wanted
          end
        end
        list
      end

      def normalize_classification(value)
        value.to_s.tr("_", " ").downcase.squeeze(" ")
      end

      def import_family(family)
        url = "#{DOWNLOAD_ROOT}#{family['family_urlname']}"
        archive = download_archive(url)
        spdx = LicenseDetector.detect(archive_license_text(archive))
        if @license == "open" && spdx.nil?
          @skipped_count += 1
          if @verbose
            Fontist.ui.say("Skipping #{family['family_name']}: " \
                           "no open license found in archive")
          end
          return
        end

        path = CreateFormula.new(url, create_formula_options(spdx)).call
        record_created(path)
      rescue StandardError => e
        @failure_count += 1
        Fontist.ui.debug(
          "FontSquirrel import failed for #{family['family_name']}: " \
          "#{e.message}",
        )
      end

      def create_formula_options(spdx)
        options = {
          formula_dir: formula_dir.to_s,
          keep_existing: !@force,
          schema_version: @schema_version,
          open_license: true,
        }
        options[:spdx_license] = spdx if spdx
        options[:import_cache] = @import_cache if @import_cache
        options[:verbose] = @verbose if @verbose
        options
      end

      def archive_license_text(archive_path)
        texts = []
        Utils::Omnizip.archive_class.new(archive_path).files do |path|
          next unless File.file?(path)
          next unless File.basename(path).match?(LICENSE_FILE_PATTERN)

          texts << File.read(path)
        end
        texts.join("\n")
      rescue StandardError
        ""
      end

      def download_archive(url)
        cache_path = @import_cache || Fontist.import_cache_path
        cache_path = Pathname.new(cache_path) if cache_path.is_a?(String)
        Fontist::Utils::Downloader.download(
          url, progress_bar: false, cache_path: cache_path
        ).path
      end

      def formula_dir
        @formula_dir ||= if @output_path
                           Pathname.new(@output_path).tap do |path|
                             FileUtils.mkdir_p(path)
                           end
                         else
                           Fontist.formulas_path.join("fontsquirrel").tap do |path|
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
