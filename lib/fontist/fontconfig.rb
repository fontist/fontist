require "cgi"

module Fontist
  class Fontconfig
    class << self
      # XML alias rules for the font relationships declared by +formulas+:
      # requesting a target family accepts the related font
      # (fontist/fontist#336).
      def alias_rules(formulas)
        alias_pairs(formulas).map do |target, family|
          <<~XML.chomp
            <alias binding="same">
              <family>#{escape_xml(target)}</family>
              <accept>
                <family>#{escape_xml(family)}</family>
              </accept>
            </alias>
          XML
        end
      end

      # [target_family, related_family] pairs, deduplicated.
      def alias_pairs(formulas)
        Array(formulas).flat_map do |formula|
          formula.all_fonts.flat_map do |font|
            rel = font.relationships
            next [] if rel.nil? || rel.empty?

            rel.target_families.filter_map do |target|
              [target, font.name] unless target.casecmp?(font.name.to_s)
            end
          end
        end.uniq
      end

      def escape_xml(value)
        CGI.escapeHTML(value.to_s)
      end
    end

    def self.update
      Fontist::RactorSupport.assert_main_ractor!("Fontconfig update")
      new.update
    end

    def self.remove(options = {})
      Fontist::RactorSupport.assert_main_ractor!("Fontconfig update")
      new(options).remove
    end

    # Regenerate the fontconfig cache when Fontist's fontconfig configuration
    # is installed, so newly installed or removed fonts become visible to
    # fontconfig clients (fontist/fontist#711). A machine without fontconfig
    # or without Fontist's configuration is left untouched. Returns true when
    # `fc-cache -f` ran.
    def self.invalidate_cache!
      Fontist::RactorSupport.assert_main_ractor!("Fontconfig cache invalidation")
      new.invalidate_cache!
    end

    def initialize(options = {})
      @options = options
    end

    def update
      ensure_fontconfig_installed
      create_config
      regenerate_fontconfig_cache
    end

    def invalidate_cache!
      return false unless config_exists? && fontconfig_installed?

      regenerate_fontconfig_cache
      true
    end

    def remove
      return handle_file_not_found unless config_exists?

      regenerate_fontconfig_cache if fontconfig_installed?
      remove_config
    end

    private

    def ensure_fontconfig_installed
      raise Errors::FontconfigNotFoundError unless fontconfig_installed?
    end

    def fontconfig_installed?
      Utils::System.fontconfig_installed?
    end

    # Rewritten on every update so installed formulas' substitution
    # aliases stay current.
    def create_config
      FileUtils.mkdir_p(File.dirname(config_path))
      File.write(config_path, config_content)
    end

    def config_path
      File.join(xdg_config_home, "fontconfig", "conf.d", "10-fontist.conf")
    end

    def xdg_config_home
      ENV["XDG_CONFIG_HOME"] || File.join(Dir.home, ".config")
    end

    def config_content
      rules = self.class.alias_rules(installed_formulas)
      alias_block = rules.map { |rule| indent_xml(rule) }.join("\n")
      alias_block = "\n#{alias_block}" unless alias_block.empty?

      <<~CONTENT
        <?xml version='1.0'?>
        <!DOCTYPE fontconfig SYSTEM 'fonts.dtd'>
        <fontconfig>
          <dir>#{self.class.escape_xml(Fontist.fonts_path)}</dir>#{alias_block}
        </fontconfig>
      CONTENT
    end

    def indent_xml(xml)
      xml.lines.map { |line| "  #{line}" }.join
    end

    def installed_formulas
      Indexes::FontistIndex.instance.fonts.filter_map do |font|
        Formula.for_installed_path(font.path)
      end.uniq(&:key)
    rescue StandardError
      []
    end

    def regenerate_fontconfig_cache
      Helpers.run("fc-cache -f")
    end

    def ensure_file_exists
      return if @options[:force]

      raise Errors::FontconfigFileNotFoundError unless File.exist?(config_path)
    end

    def config_exists?
      File.exist?(config_path)
    end

    def handle_file_not_found
      return if @options[:force]

      raise Errors::FontconfigFileNotFoundError
    end

    def remove_config
      FileUtils.rm(config_path)
    end
  end
end
