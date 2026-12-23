# frozen_string_literal: true

module Fontist
  # The Rust tier (fontist-rs's formula/weights engine via the in-gem
  # magnus extension ext/fontist_native). When compiled, the hot weight
  # paths route through it; the Ruby implementations remain the
  # reference and the fallback (FONTIST_PURE_RUBY=1 forces Ruby at
  # runtime; FONTIST_NATIVE=0 skips the extension at install and
  # runtime).
  module Native
    class << self
      # Probed once per Ractor (context information). The extension file
      # absent (a source install without cargo) or a load failure leaves
      # every call on the Ruby tier.
      def available?
        return false if ENV["FONTIST_PURE_RUBY"] == "1"
        return false if ENV["FONTIST_NATIVE"] == "0"

        # A worker Ractor never calls the extension: Ruby 4's Ractor guards
        # flag extension methods as ractor-unsafe (Ractor::UnsafeError), so
        # workers always run the Ruby tier (fontist/fontist#643).
        return false if RactorSupport.non_main_ractor?

        Fontist.context.local_fetch(:native_available) { extension_loaded? }
      end

      private

      # Whether the Rust extension for this Ruby loads and answers.
      def extension_loaded?
        abi = RUBY_VERSION.split(".")[0, 2].join(".")
        begin
          require "fontist/#{abi}/fontist_native"
        rescue LoadError
          require "fontist/fontist_native"
        end
        respond_to?(:canonical_for) && true
      rescue StandardError, ScriptError
        false
      end
    end
  end
end
