# frozen_string_literal: true

require "rbconfig"

module Fontist
  # The `:ffi` product-kernel tier: the fontist-rs kernel through its C ABI
  # (ext/fontist_cdylib, loaded with the optional `ffi` gem). Uses the
  # shared {Fontist::KernelSurface} operations over the same JSON protocol
  # as the magnus extension. Platform gems bundle the shared library under
  # lib/fontist/ffi/; a source install without one leaves the tier
  # unavailable and {Fontist::Engine} falls through to Ruby.
  module Ffi
    ABI_VERSION = 1
    LIBRARY = "fontist_cdylib"
    KERNEL_REV = Fontist::Native::KERNEL_REV

    extend Fontist::KernelSurface

    class << self
      # Probed once per Ractor. A missing `ffi` gem, missing library, ABI
      # mismatch or a library built from another kernel rev is a plain false,
      # never an exception.
      def available?
        return false if ENV["FONTIST_PURE_RUBY"] == "1"
        return false if ENV["FONTIST_FFI"] == "0"
        return false if RactorSupport.non_main_ractor?

        Fontist.context.local_fetch(:ffi_available) { probe }
      end

      # Forget the memoised probe and the loaded library.
      def reset!
        Fontist.context.local_delete(:ffi_available)
        @binding = nil
      end

      private

      def probe
        require "ffi"
        path = library_path
        return false unless path

        binding = bind(path)
        return false unless binding.fontist_abi_version == ABI_VERSION
        return false unless binding.fontist_kernel_rev == KERNEL_REV

        @binding = binding
        true
      rescue StandardError, ScriptError, LoadError
        @binding = nil
        false
      end

      def bind(path)
        Module.new do
          extend FFI::Library

          ffi_lib path
          attach_function :fontist_abi_version, [], :uint32
          attach_function :fontist_kernel_rev, [], :string
          attach_function :fontist_call,
                          %i[uint32 pointer size_t pointer pointer], :int32
          attach_function :fontist_result_free, %i[pointer size_t], :void
        end
      end

      # FONTIST_CDYLIB overrides the library path (tests, custom builds).
      def library_path
        override = ENV.fetch("FONTIST_CDYLIB", "").strip
        return override unless override.empty?

        path = File.expand_path("ffi/#{library_filename}", __dir__)
        path if File.file?(path)
      end

      def library_filename
        extension = case RbConfig::CONFIG["host_os"]
                    when /darwin/ then "dylib"
                    when /mswin|mingw|cygwin/ then "dll"
                    else "so"
                    end
        prefix = extension == "dll" ? "" : "lib"
        "#{prefix}#{LIBRARY}.#{extension}"
      end

      # Transport for {Fontist::KernelSurface}: the C ABI `fontist_call`.
      def kernel_json_call(operation, input)
        raise KernelSurface::CallError, "the ffi tier is not loaded" unless @binding

        bytes = input.b
        buffer = FFI::MemoryPointer.new(:uint8, [bytes.bytesize, 1].max)
        buffer.put_bytes(0, bytes) unless bytes.empty?
        out_ptr = FFI::MemoryPointer.new(:pointer)
        out_len = FFI::MemoryPointer.new(:size_t)
        status = @binding.fontist_call(operation, buffer, bytes.bytesize,
                                       out_ptr, out_len)
        ptr = out_ptr.read_pointer
        len = out_len.read(:size_t)
        begin
          output = len.positive? ? ptr.read_bytes(len) : "".b
        ensure
          @binding.fontist_result_free(ptr, len)
        end
        text = output.force_encoding(Encoding::UTF_8)
        raise KernelSurface::CallError, text unless status.zero?

        text
      end
    end
  end
end
