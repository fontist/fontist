# frozen_string_literal: true

module Fontist
  # Product-kernel tier selection: the Rust-backed tiers over fontist-rs
  # (:native through the magnus extension, :ffi through the C ABI cdylib)
  # with the Ruby reference tier as the floor.
  #
  #   FONTIST_ENGINE=ruby|native|ffi|auto   (default auto: native, ffi, ruby)
  #   FONTIST_ENGINE_STRICT=1               (a forced tier that is
  #                                          unavailable raises instead of
  #                                          falling back to Ruby)
  #   FONTIST_PURE_RUBY=1                   (legacy: the Ruby tier)
  #   FONTIST_NATIVE=0                      (legacy: no native extension)
  #   FONTIST_FFI=0                         (no FFI cdylib)
  #
  # A worker Ractor always runs the Ruby tier (extension methods are
  # ractor-unsafe and the FFI boundary stays in the main Ractor).
  module Engine
    class Error < StandardError; end
    class TierUnavailable < Error; end

    SELECTIONS = RactorSupport.deep_freeze(%w[ruby native ffi auto])
    STRICT_ON = RactorSupport.deep_freeze(%w[1 true yes on])
    AUTO_ORDER = RactorSupport.deep_freeze(%i[native ffi ruby])

    class << self
      # The tier serving this Ractor: :native, :ffi or :ruby.
      def tier
        Fontist.context.local_fetch(:fontist_engine_tier) { resolve_tier }
      end

      # Whether a Rust-backed tier (not the Ruby reference) is selected.
      def available?
        tier != :ruby
      end

      # The tier module answering the kernel operations.
      def tier_module
        case tier
        when :native then Fontist::Native
        when :ffi then Fontist::Ffi
        else Fontist::RubyTier
        end
      end

      # Every tier this process can serve right now, Rust-backed first.
      def available_tiers
        AUTO_ORDER.select { |name| tier_available?(name) }
      end

      def canonical_for(style_name)
        tier_module.canonical_for(style_name)
      end

      def pure_weight_name(suffix)
        tier_module.pure_weight_name(suffix)
      end

      def declared_weights_from_yaml(yaml)
        tier_module.declared_weights_from_yaml(yaml)
      end

      def build_indexes(files, formulas_dir)
        tier_module.build_indexes(files, formulas_dir)
      end

      def css_faces(names)
        tier_module.css_faces(names)
      end

      def file_weight(font_path, font_index: nil)
        tier_module.file_weight(font_path, font_index: font_index)
      end

      def weights_for(family, located, declared)
        tier_module.weights_for(family, located, declared)
      end

      def manifest_locate(family, styles, located, spec)
        tier_module.manifest_locate(family, styles, located, spec)
      end

      def manifest_select_located(located, spec)
        tier_module.manifest_select_located(located, spec)
      end

      def manifest_group_paths(located)
        tier_module.manifest_group_paths(located)
      end

      def plan_install(formula_yaml, family, requested, present)
        tier_module.plan_install(formula_yaml, family, requested, present)
      end

      def format_spec(options)
        tier_module.format_spec(options)
      end

      def parse_instance_coordinates(instance)
        tier_module.parse_instance_coordinates(instance)
      end

      # Forget the resolved tier and both tier probes (tests, or after
      # installing a binary).
      def reset!
        Fontist.context.local_delete(:fontist_engine_tier)
        Fontist::Native.reset!
        Fontist::Ffi.reset!
      end

      private

      def resolve_tier
        return :ruby if RactorSupport.non_main_ractor?

        selection = config_from_env
        return :ruby if selection == "ruby"

        if selection == "auto"
          return AUTO_ORDER.find { |name| tier_available?(name) } || :ruby
        end

        forced = selection.to_sym
        return forced if tier_available?(forced)

        if strict?
          raise TierUnavailable,
                "FONTIST_ENGINE=#{selection} with FONTIST_ENGINE_STRICT=1 " \
                "but the #{selection} tier is not available"
        end
        :ruby
      end

      def config_from_env
        selection = ENV.fetch("FONTIST_ENGINE", "auto").strip.downcase
        selection = "auto" if selection.empty?
        unless SELECTIONS.include?(selection)
          raise Error,
                "FONTIST_ENGINE must be one of #{SELECTIONS.join(', ')}, " \
                "got #{selection.inspect}"
        end
        selection
      end

      def strict?
        STRICT_ON.include?(ENV.fetch("FONTIST_ENGINE_STRICT", "")
          .strip.downcase)
      end

      def tier_available?(name)
        case name
        when :native then Fontist::Native.available?
        when :ffi then Fontist::Ffi.available?
        when :ruby then true
        else false
        end
      end
    end
  end
end
