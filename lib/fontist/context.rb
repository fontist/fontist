# frozen_string_literal: true

module Fontist
  # The state a Ractor runs with (fontist/fontist#643).
  #
  # A Context keeps two kinds of state apart:
  #
  # * **Global read-only content** ({State}): the installed-font indexes,
  #   the system and fontist font paths, and the module settings. The boot
  #   phase — {Fontist.publish_ractor_state!}, main Ractor only — captures
  #   it once as a deeply frozen, shareable value every Ractor may read.
  # * **Context information** (the per-Ractor memos: scans, parsed
  #   documents, caches, flags): they stay with the Ractor that derived them
  #   — never a class instance variable — and are shared only when a value
  #   is explicitly made shareable.
  #
  # @example Boot phase, then a worker lookup
  #   Fontist.publish_ractor_state!({ "Arial" => nil })
  #   Ractor.new do
  #     Fontist::Manifest.from_hash({ "Arial" => nil }, locations: true).to_hash
  #   end.value
  class Context
    # The global read-only content. Plain data only — strings, integers,
    # booleans, symbols, arrays and hashes — so it can be made shareable.
    State = Struct.new(:settings, :system_font_paths, :fontist_font_paths,
                       :indexes, keyword_init: true)

    # A worker Ractor ran without the boot phase: a lookup cannot proceed
    # read-only, so the caller learns the boot phase was skipped instead of
    # silently seeing an empty index.
    class NotPublishedError < Errors::GeneralError
      def initialize(what = nil)
        super(
          "Fontist's Ractor state has not been published. " \
          "Call Fontist.publish_ractor_state! in the main Ractor (after " \
          "font installation, before worker Ractors spawn) so compile-time " \
          "lookups can read the shareable context." +
            (what ? " (while reading: #{what})" : "")
        )
      end
    end

    class << self
      # The published read-only state: a deeply frozen, shareable State, or
      # nil before the boot phase. A worker may read it (it is shareable);
      # only the main Ractor assigns it.
      attr_reader :published_state

      # Publish +state+ ({State}) as the global read-only content. Main
      # Ractor only; every call replaces the previous state.
      def publish!(state)
        RactorSupport.assert_main_ractor!("Fontist.publish_ractor_state!")

        @published_state = RactorSupport.shareable(state)
        unless RactorSupport.shareable?(@published_state)
          raise Errors::GeneralError,
                "the published fontist context is not shareable"
        end

        @published_state
      end

      # Whether the boot phase published a state.
      def published?
        !published_state.nil?
      end

      # Drop the published state (main Ractor only: tests, a republish from
      # scratch).
      def reset!
        RactorSupport.assert_main_ractor!("Fontist::Context.reset!")

        @published_state = nil
      end

      # The context of the current Ractor: in the main Ractor a live context
      # (no published state, everything is derived from disk), in a worker
      # the published read-only state.
      def current
        RactorSupport.local_fetch(:fontist_context) do
          if RactorSupport.non_main_ractor?
            new(published_state || raise(NotPublishedError.new))
          else
            new(nil)
          end
        end
      end

      # Forget the current Ractor's context and every context memo (tests).
      # Settings are kept: they are set by the caller, not by the Ractor.
      def forget!
        store = RactorSupport.store
        store.delete(:fontist_context)
        store.each_key do |key|
          store.delete(key) if key.to_s.start_with?("context.") &&
            !key.to_s.start_with?("context.setting.")
        end
      end
    end

    # @param state [State, nil] the published read-only state (nil in the
    #   main Ractor, where content is derived from disk)
    def initialize(state)
      @state = state
    end

    # The global read-only content. Raises in a worker when the boot phase
    # was skipped; nil in the main Ractor.
    def state
      if @state.nil? && RactorSupport.non_main_ractor?
        raise NotPublishedError.new
      end

      @state
    end

    # A global read-only value by +key+ (a State member): the published one
    # in a worker, the per-Ractor memo of the block's result in the main
    # Ractor.
    def read_only(key, &block)
      return state.public_send(key) if RactorSupport.non_main_ractor?

      local_fetch(key, &block)
    end

    # The published entries of one font index (:fontist, :user, :system).
    # Workers only: raises when the boot phase was skipped or the published
    # state predates the index.
    def index_entries(name)
      entries = state.indexes[name]
      unless entries
        raise NotPublishedError.new(
          "the #{name} font index (publish again: the state predates it)",
        )
      end

      entries
    end

    # A module-level setting: the per-Ractor override when set, else the
    # published value in a worker, else +default+ (a Proc is called).
    def setting(key, default = nil)
      local = local_get(:"setting.#{key}")
      return local unless local.nil?

      if RactorSupport.non_main_ractor? && state.settings.key?(key)
        return state.settings[key]
      end

      default.is_a?(Proc) ? default.call : default
    end

    def set_setting(key, value)
      local_set(:"setting.#{key}", value)
    end

    # Context information: per-Ractor memos (never shared unless a value is
    # explicitly made shareable).
    def local_fetch(key, &block)
      RactorSupport.local_fetch(:"context.#{key}", &block)
    end

    def local_set(key, value)
      RactorSupport.local_set(:"context.#{key}", value)
    end

    def local_get(key)
      RactorSupport.local_get(:"context.#{key}")
    end

    def local_delete(key)
      RactorSupport.local_delete(:"context.#{key}")
    end
  end
end
