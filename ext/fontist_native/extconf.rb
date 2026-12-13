# frozen_string_literal: true

# No Rust toolchain, a non-CRuby engine, an explicit opt-out, or an rb_sys
# configuration failure: the source gem installs cleanly and the Ruby
# implementations answer. A build that FAILS at make time (e.g. an MSVC
# cargo against RubyInstaller's MinGW headers on a native Windows runner)
# degrades the same way through the wrapper Makefile below. FONTIST_NATIVE=1
# turns every one of these into a hard failure, for environments where the
# extension is required.

RB_SYS_MAKEFILE = "Makefile.rb_sys"

def write_noop_makefile!(reason)
  FileUtils.rm_f(["Makefile", RB_SYS_MAKEFILE])
  warn "fontist: skipping the Rust extension (#{reason}) " \
       "(pure-Ruby implementations will be used)"
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
    distclean:
    .PHONY: all install clean distclean
  MAKEFILE
  exit 0
end

# Wraps the rb_sys Makefile so that a failing build/install/clean leaves the
# gem installed without the extension.
def wrap_rust_makefile
  return if ENV["FONTIST_NATIVE"] == "1"

  File.rename("Makefile", RB_SYS_MAKEFILE)
  warning = %(echo "fontist: the native extension did not build; the pure-Ruby implementations serve.")
  targets = %w[all install clean distclean].map do |target|
    "#{target}:\n\t$(MAKE) -f #{RB_SYS_MAKEFILE} #{target} || #{warning}\n"
  end
  File.write("Makefile", "#{targets.join}\n.PHONY: all install clean distclean\n")
end

require "mkmf"
require "fileutils"

hard = ENV["FONTIST_NATIVE"] == "1"

if !hard && ENV["FONTIST_PURE_RUBY"] == "1"
  write_noop_makefile!("FONTIST_PURE_RUBY=1")
end
write_noop_makefile!("FONTIST_NATIVE=0") if ENV["FONTIST_NATIVE"] == "0"
write_noop_makefile!(RUBY_ENGINE) if !hard && RUBY_ENGINE != "ruby"

unless hard || find_executable("cargo")
  write_noop_makefile!("no cargo on PATH")
end

begin
  require "rb_sys/mkmf"
  create_rust_makefile("fontist/fontist_native") do |r|
    r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym
    if RbConfig::CONFIG["host_os"].include?("darwin")
      r.extra_rustflags = %w[-C link-arg=-Wl,-undefined,dynamic_lookup]
    end
    r.use_stable_api_compiled_fallback = true
    r.force_install_rust_toolchain = false
  end
  wrap_rust_makefile
rescue LoadError
  raise if hard

  write_noop_makefile!("the rb_sys gem is not installed")
rescue StandardError => e
  raise if hard

  write_noop_makefile!("rb_sys could not configure the build: #{e.message.lines.first.to_s.strip}")
end
