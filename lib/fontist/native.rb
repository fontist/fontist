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
      # Probed once. The extension file absent (a source install without
      # cargo) or a load failure leaves every call on the Ruby tier.
      def available?
        return false if ENV["FONTIST_PURE_RUBY"] == "1"
        return false if ENV["FONTIST_NATIVE"] == "0"
        return @available if instance_variable_defined?(:@available)

        @available = begin
          abi = RUBY_VERSION.split(".")[0, 2].join(".")
          require "fontist/#{abi}/fontist_native"
        rescue LoadError
          begin
            require "fontist/fontist_native"
          rescue LoadError
            return false
          end
        end
        respond_to?(:canonical_for) && true
      rescue StandardError, ScriptError
        false
      end
    end
  end
end
