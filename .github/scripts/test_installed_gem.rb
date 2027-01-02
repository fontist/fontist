#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for an installed fontist gem — runs AFTER `gem install`, never
# against the source tree. The magnus extension and the FFI cdylib are both
# hard requirements on the platform gems: the whole product kernel runs on
# the Rust tiers.

def pass(msg)
  puts "  PASS: #{msg}"
end

def fail(msg)
  puts "  FAIL: #{msg}"
  exit 1
end

puts "Test 1: Loading fontist..."
require "fontist"
pass "loaded fontist #{Fontist::VERSION}"

puts "Test 2: Native extension availability..."
if Fontist::Native.available?
  pass "magnus engine available"
else
  fail "Fontist::Native is not available — the engine did not load"
end

if Fontist::Engine.tier == :native
  pass "the native tier is selected by default"
else
  fail "default tier is #{Fontist::Engine.tier.inspect}, expected :native"
end

puts "Test 3: The weight paths serve through the engine..."
bold = Fontist::Weights.canonical_for("Bold Italic")
fail "canonical_for('Bold Italic') returned #{bold.inspect}, expected 700" unless bold == 700

pure = Fontist::Native.pure_weight_name("Bold Italic")
fail "pure_weight_name('Bold Italic') returned false" unless pure == true

pass "canonical_for and pure_weight_name answer natively"

# `canonical_for` from the pure-Ruby tier: a child process, because the tier
# is chosen when the gem loads.
puts "Test 4: Native and pure-Ruby tiers agree..."
require "tempfile"
require "open3"
child = Tempfile.new(["fontist_pure", ".rb"])
child.write(<<~RUBY)
  require "fontist"
  abort "FAIL: the engine loaded under FONTIST_PURE_RUBY=1" if Fontist::Native.available?
  abort "FAIL: tier is \#{Fontist::Engine.tier.inspect}" unless Fontist::Engine.tier == :ruby
  puts Fontist::Weights.canonical_for("SemiBold Italic")
  puts Fontist::Weights.canonical_for("Black Italic")
RUBY
child.close
stdout, stderr, status = Open3.capture3({ "FONTIST_PURE_RUBY" => "1" }, RbConfig.ruby, child.path)
unless status.success?
  fail "the pure-Ruby tier failed (#{status.exitstatus}): #{stdout}#{stderr}"
end

ruby_values = stdout.split("\n").map(&:to_i)
native_values = ["SemiBold Italic", "Black Italic"].map { |s| Fontist::Weights.canonical_for(s) }
if ruby_values == native_values && native_values == [600, 900]
  pass "both tiers answer identically (#{native_values.inspect})"
else
  fail "tiers disagree: native=#{native_values.inspect} pure-Ruby=#{ruby_values.inspect}"
end

puts "Test 5: FFI tier..."
if Fontist::Ffi.available?
  ffi_child = Tempfile.new(["fontist_ffi", ".rb"])
  ffi_child.write(<<~RUBY)
    require "fontist"
    abort "FAIL: tier is \#{Fontist::Engine.tier.inspect}" unless Fontist::Engine.tier == :ffi
    abort "FAIL: canonical_for mismatch" unless Fontist::Weights.canonical_for("SemiBold Italic") == 600
    abort "FAIL: weights_for mismatch" unless Fontist::Font.weights_for("No Such Family").empty?
    puts "ok"
  RUBY
  ffi_child.close
  stdout, stderr, status = Open3.capture3(
    { "FONTIST_ENGINE" => "ffi", "FONTIST_ENGINE_STRICT" => "1" },
    RbConfig.ruby, ffi_child.path,
  )
  if status.success? && stdout.include?("ok")
    pass "the ffi tier loads and answers (tiers: #{Fontist::Engine.available_tiers.join(', ')})"
  else
    fail "the FFI tier failed (#{status.exitstatus}): #{stdout}#{stderr}"
  end
else
  fail "Fontist::Ffi is not available — the FFI cdylib did not ship or load"
end

puts "Test 6: Platform font listing and incremental reload..."
platform_enabled = RbConfig::CONFIG["host_os"]
  .match?(/darwin|mswin|mingw|msys|cygwin/)
if platform_enabled
  native = Fontist::Native.platform_listing
  fail "the native tier's platform listing is unavailable" unless native.available?
  fail "the native tier listed no platform fonts" if native.fonts.empty?
  pass "native platform listing answered (#{native.fonts.size} faces, " \
       "#{native.files.size} files)"

  ffi_platform = Fontist::Ffi.platform_listing
  unless ffi_platform.available? && !ffi_platform.files.empty?
    fail "the ffi tier's platform listing is unavailable or empty"
  end
  pass "ffi platform listing answered (#{ffi_platform.files.size} files)"

  catalog = Fontist::Discovery::Catalog.new
  catalog.set_platform_listing(true)
  delta = catalog.refresh
  unless delta.generation == 1 && !delta.added.empty?
    fail "platform catalog refresh returned #{delta.inspect}"
  end
  pass "catalog refresh integrated #{delta.added.size} platform files"
else
  pass "no native platform listing source on this platform (folder discovery)"
end

reload = Fontist::SystemFont.reload(platform: platform_enabled)
unless reload.respond_to?(:added) && reload.respond_to?(:removed)
  fail "SystemFont.reload returned #{reload.inspect}"
end
if platform_enabled
  added_keys = reload.added.map do |file|
    Fontist::Discovery.catalog_file_key(file.path)
  end
  platform_files = Fontist::Discovery.platform_files
  included = platform_files.any? do |path|
    added_keys.include?(Fontist::Discovery.catalog_file_key(path))
  end
  unless included
    fail "SystemFont.reload(platform: true) did not include a platform file"
  end
  pass "SystemFont.reload included platform-listed files"
end
pass "SystemFont.reload returned a delta (generation #{reload.generation})"

puts ""
puts "All tests passed!"
exit 0
