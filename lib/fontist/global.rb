# frozen_string_literal: true

module Fontist
  # The global read-only content every Ractor may read (fontist/fontist#643).
  #
  # Global content is shared by design: the installed-font indexes, the
  # system and fontist font paths, and the module settings are captured once
  # by the boot phase ({Fontist.publish_ractor_state!}, main Ractor only)
  # and published as a deeply frozen, shareable value. Plain data only —
  # strings, integers, booleans, symbols, arrays and hashes — so it can be
  # made shareable. Everything a Ractor merely derives while it runs is
  # context information instead ({Fontist::Context}), never global.
  class Global
    # @return [Hash] the module settings a worker reads (formulas_path,
    #   import_cache_path, preferred_family, use_cache, platform_fonts,
    #   interactive, auto_overwrite, ui_level, user_os)
    attr_reader :settings

    # @return [Array<String>] the system font paths of the boot phase
    attr_reader :system_font_paths

    # @return [Array<String>] the fontist-managed font paths of the boot phase
    attr_reader :fontist_font_paths

    # @return [Hash<Symbol, Array<Hash>>] the installed-font index entries
    #   per index (:fontist, :user, :system)
    attr_reader :indexes

    def initialize(settings:, system_font_paths:, fontist_font_paths:, indexes:)
      @settings = settings
      @system_font_paths = system_font_paths
      @fontist_font_paths = fontist_font_paths
      @indexes = indexes
    end

    class << self
      # The published global content: a deeply frozen, shareable Global, or
      # nil before the boot phase. A worker may read it (it is shareable);
      # only the main Ractor assigns it.
      attr_reader :published

      # Publish +global+ as the global read-only content. Main Ractor only;
      # every call replaces the previous content.
      def publish!(global)
        RactorSupport.assert_main_ractor!("Fontist.publish_ractor_state!")

        @published = RactorSupport.shareable(global)
        unless RactorSupport.shareable?(@published)
          raise Errors::GeneralError,
                "the published fontist global content is not shareable"
        end

        @published
      end

      # Whether the boot phase published the global content.
      def published?
        !published.nil?
      end

      # Drop the published global content (main Ractor only: tests, a
      # republish from scratch).
      def reset!
        RactorSupport.assert_main_ractor!("Fontist::Global.reset!")

        @published = nil
      end
    end
  end
end
