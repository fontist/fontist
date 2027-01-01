# frozen_string_literal: true

module Fontist
  # The `:native` product-kernel tier: fontist-rs's product kernel through
  # the in-gem magnus extension (ext/fontist_native). The Ruby
  # implementations in lib/fontist/ruby_tier.rb remain the reference and the
  # fallback; {Fontist::Engine} picks the tier.
  #
  # The extension binds the hot old surfaces directly (canonical_for,
  # pure_weight_name, declared_weights_from_yaml, build_indexes, css_faces);
  # the remaining operations come from {Fontist::KernelSurface} over the
  # shared JSON protocol (magnus `kernel_dispatch`).
  module Native
    # The fontist-rs commit the extension is built from: the `rev` of the
    # fontist pin in ext/fontist_kernel/Cargo.toml, which each build embeds.
    # A binary built from another rev counts as unavailable instead of
    # serving old behaviour.
    KERNEL_REV = "c4e1043bdadc61b8688b727c90debfaa62c826da"

    extend Fontist::KernelSurface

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

      # Forget the memoised probe (tests, or after installing the extension).
      def reset!
        Fontist.context.local_delete(:native_available)
      end

      private

      # Whether the Rust extension for this Ruby loads and answers, from the
      # kernel rev this gem pins.
      def extension_loaded?
        abi = RUBY_VERSION.split(".")[0, 2].join(".")
        begin
          require "fontist/#{abi}/fontist_native"
        rescue LoadError
          require "fontist/fontist_native"
        end
        kernel_rev == KERNEL_REV
      rescue StandardError, ScriptError, NoMethodError
        false
      end

      # Transport for {Fontist::KernelSurface}: the magnus `kernel_dispatch`
      # entry point (operation number + JSON in, JSON out).
      def kernel_json_call(operation, input)
        kernel_dispatch(operation, input)
      rescue StandardError => e
        raise KernelSurface::CallError, e.message
      end
    end
  end
end
