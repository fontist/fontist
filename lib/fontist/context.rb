# frozen_string_literal: true

module Fontist
  # The state a Ractor runs with (fontist/fontist#643).
  #
  # A Context keeps the two kinds of state apart:
  #
  # * **Global read-only content** ({Global}): shared by design — published
  #   once by the boot phase as a shareable value every Ractor may read.
  # * **Context information** (the per-Ractor memos: scans, parsed
  #   documents, caches, flags): not shared — they stay with the Ractor that
  #   derived them, never in a class instance variable, and cross a Ractor
  #   boundary only when a value is explicitly made shareable.
  #
  # In the main Ractor the context derives everything from disk (and may
  # install, rebuild and publish); in a worker it reads the published global
  # content and memoizes only what it derived itself.
  #
  # @example Boot phase, then a worker lookup
  #   Fontist.publish_ractor_state!({ "Arial" => nil })
  #   Ractor.new do
  #     Fontist::Manifest.from_hash({ "Arial" => nil }, locations: true).to_hash
  #   end.value
  class Context
    # A worker Ractor ran without the boot phase: a lookup cannot proceed
    # read-only, so the caller learns the boot phase was skipped instead of
    # silently seeing an empty index.
    class NotPublishedError < Errors::GeneralError
      def initialize(what = nil)
        super(
          "Fontist's Ractor state has not been published. " \
          "Call Fontist.publish_ractor_state! in the main Ractor (after " \
          "font installation, before worker Ractors spawn) so compile-time " \
          "lookups can read the shareable global content." +
            (what ? " (while reading: #{what})" : "")
        )
      end
    end

    class << self
      # The context of the current Ractor: an explicit context installed by
      # {.with}, else in the main Ractor a live context (no published global
      # content, everything is derived from disk), in a worker the published
      # global content.
      def current
        override = RactorSupport.local_get(:context_override)
        return override if override

        RactorSupport.local_fetch(:fontist_context) do
          if RactorSupport.non_main_ractor?
            new(Global.published || raise(NotPublishedError.new),
                scope: :default)
          else
            new(nil, scope: :default)
          end
        end
      end

      # Run the block with +context+ as {.current}, restoring the previous
      # context afterwards. The context owns its own memos and settings, so
      # two contexts in one Ractor never share derived state.
      # rubocop:disable-next Metrics/MethodLength
      def with(context)
        unless context.is_a?(self)
          raise ArgumentError,
                "expected a Fontist::Context, got #{context.class}"
        end

        previous = RactorSupport.local_get(:context_override)
        RactorSupport.local_set(:context_override, context)
        begin
          yield
        ensure
          if previous.nil?
            RactorSupport.local_delete(:context_override)
          else
            RactorSupport.local_set(:context_override, previous)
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

    # @param global [Global, nil] the published global content (nil in the
    #   main Ractor, where content is derived from disk)
    # @param scope [Symbol, nil] memo namespace; explicit contexts get their
    #   own namespace so they never share derived state with the default one
    def initialize(global = nil, scope: nil)
      @global = global
      @scope = scope || :"ctx_#{object_id}"
    end

    # The global read-only content. Raises in a worker when the boot phase
    # was skipped; nil in the main Ractor.
    def global
      if @global.nil? && RactorSupport.non_main_ractor?
        raise NotPublishedError.new
      end

      @global
    end

    # Whether this context must stay read-only: a worker Ractor, or an
    # explicit context created with published global content.
    def read_only?
      !@global.nil? || RactorSupport.non_main_ractor?
    end

    # A global read-only value by +key+ (a Global reader): the published one
    # in a read-only context, the per-context memo of the block's result in
    # the main Ractor.
    def read_only(key, &block)
      return @global.public_send(key) if @global

      local_fetch(key, &block)
    end

    # The published entries of one font index (:fontist, :user, :system).
    # Workers only: raises when the boot phase was skipped or the published
    # content predates the index.
    def index_entries(name)
      entries = global.indexes[name]
      unless entries
        raise NotPublishedError.new(
          "the #{name} font index (publish again: the content predates it)",
        )
      end

      entries
    end

    # A module-level setting: the context override when set, else the
    # published value in a read-only context, else +default+ — a Proc
    # argument or a block — called for the value.
    def setting(key, default = nil, &block)
      local = local_get(:"setting.#{key}")
      return local unless local.nil?

      published = published_setting(key)
      return published unless published.nil?

      fallback = block || default
      fallback.is_a?(Proc) ? fallback.call : fallback
    end

    def set_setting(key, value)
      local_set(:"setting.#{key}", value)
    end

    # Context information: per-context memos (never shared unless a value is
    # explicitly made shareable).
    def local_fetch(key, &block)
      RactorSupport.local_fetch(scoped_key(key), &block)
    end

    def local_set(key, value)
      RactorSupport.local_set(scoped_key(key), value)
    end

    def local_get(key)
      RactorSupport.local_get(scoped_key(key))
    end

    def local_delete(key)
      RactorSupport.local_delete(scoped_key(key))
    end

    private

    def published_setting(key)
      return nil unless @global

      settings = @global.settings
      settings[key] if settings.key?(key)
    end

    def scoped_key(key)
      if @scope == :default
        :"context.#{key}"
      else
        :"context.#{@scope}.#{key}"
      end
    end
  end
end
