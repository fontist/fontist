# frozen_string_literal: true

# No Rust toolchain, a non-CRuby engine, or an explicit opt-out: the
# source gem installs cleanly and the Ruby implementations answer.
def write_noop_makefile!(reason)
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "fontist: skipping the Rust extension (#{reason}) " \
       "(pure-Ruby implementations will be used)"
  exit 0
end

write_noop_makefile!("FONTIST_PURE_RUBY=1") if ENV["FONTIST_PURE_RUBY"] == "1"
write_noop_makefile!("FONTIST_NATIVE=0") if ENV["FONTIST_NATIVE"] == "0"
write_noop_makefile!(RUBY_ENGINE) if RUBY_ENGINE != "ruby"

require "mkmf"

unless ENV["FONTIST_NATIVE"] == "1" || find_executable("cargo")
  write_noop_makefile!("no cargo on PATH")
end

require "rb_sys/mkmf"

create_rust_makefile("fontist/fontist_native") do |r|
  r.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym
  if RbConfig::CONFIG["host_os"].include?("darwin")
    r.extra_rustflags = %w[-C link-arg=-Wl,-undefined,dynamic_lookup]
  end
  r.use_stable_api_compiled_fallback = true
  r.force_install_rust_toolchain = false
end
