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
      # The context of the current Ractor: in the main Ractor a live context
      # (no published global content, everything is derived from disk), in a
      # worker the published global content.
      def current
        RactorSupport.local_fetch(:fontist_context) do
          if RactorSupport.non_main_ractor?
            new(Global.published || raise(NotPublishedError.new))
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

    # @param global [Global, nil] the published global content (nil in the
    #   main Ractor, where content is derived from disk)
    def initialize(global)
      @global = global
    end

    # The global read-only content. Raises in a worker when the boot phase
    # was skipped; nil in the main Ractor.
    def global
      if @global.nil? && RactorSupport.non_main_ractor?
        raise NotPublishedError.new
      end

      @global
    end

    # A global read-only value by +key+ (a Global reader): the published one
    # in a worker, the per-Ractor memo of the block's result in the main
    # Ractor.
    def read_only(key, &block)
      return global.public_send(key) if RactorSupport.non_main_ractor?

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

    # A module-level setting: the per-Ractor override when set, else the
    # published value in a worker, else +default+ — a Proc argument or a
    # block — called for the value.
    def setting(key, default = nil, &block)
      local = local_get(:"setting.#{key}")
      return local unless local.nil?

      if RactorSupport.non_main_ractor? && global.settings.key?(key)
        return global.settings[key]
      end

      fallback = block || default
      fallback.is_a?(Proc) ? fallback.call : fallback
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
