#!/usr/bin/env ruby
# frozen_string_literal: true

# Smoke test for an installed fontist gem — runs AFTER `gem install`, never
# against the source tree. The magnus extension is a hard requirement on the
# platform gems: the whole product is the Rust weight-resolution path.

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
child = Tempfile.new(["fontist_pure", ".rb"])
child.write(<<~RUBY)
  require "fontist"
  abort "FAIL: the engine loaded under FONTIST_PURE_RUBY=1" if Fontist::Native.available?
  puts Fontist::Weights.canonical_for("SemiBold Italic")
  puts Fontist::Weights.canonical_for("Black Italic")
RUBY
child.close
require "open3"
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

puts ""
puts "All tests passed!"
exit 0
