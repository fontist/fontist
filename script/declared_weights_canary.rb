#!/usr/bin/env ruby
# frozen_string_literal: true

# Declared-weights canary for the fontist formulas corpus.
#
# Every public family the metanorma corpus declares by weight must have
# each declared weight covered by Fontist::Font.weights_for after a
# weights install. When the formulas tree moves under a declaration — a
# family's key changing hands, a sibling formula declaring a stale
# weight, an install leg that can no longer reach a cut — the declared
# weight stops resolving and the consumer's renderer silently loses the
# face. This is the tripwire that ran too late for Lato (2026-12-08) and
# Nacelle (2026-12-07); it runs nightly against the live tree so the
# formulas repo turns this red, not a downstream render.
#
# The private formulas (Stone Sans, Univers LT Std, PF Bague) need the
# same canary in the private corpus's own CI; they cannot install here.
#
# Usage: ruby .github/scripts/declared_weights_canary.rb
# Env:   FONTIST_PATH (a clean path; the script installs into it)

require "fontist"

CANARY = {
  "Nacelle" => [300, 400, 600],
  "Lato" => [300, 400, 700, 900],
  "Noto Sans Condensed" => [400, 700],
  "Noto Sans Condensed Light" => [300],
  "Montserrat" => [400, 800],
  "Source Sans 3" => [400, 600, 700, 800],
  "Jost" => [300, 400, 600],
  "Carlito" => [400, 700],
  "Fira Code" => [400, 700],
}.freeze

failures = []

CANARY.each do |family, declared|
  begin
    Fontist::Font.install(family, weights: declared,
                                  confirmation: "yes", no_progress: true)
  rescue Fontist::Errors::GeneralError, StandardError => e
    failures << "#{family}: install failed (#{e.class}: #{e.message})"
    next
  end

  reported = Fontist::Font.weights_for(family).map { |c| c[:weight] }
  missing = declared - reported
  if missing.empty?
    puts "OK  #{family} [#{declared.join(', ')}]"
  else
    puts "FAIL #{family}: declared #{declared.join(', ')} but weights_for " \
         "reports #{reported.uniq.sort.join(', ')} — missing #{missing.join(', ')}"
    failures << "#{family}: missing weights #{missing.join(', ')}"
  end
end

if failures.empty?
  puts "\nAll declared weights resolve for the canary families"
  exit 0
else
  puts "\n#{failures.size} canary failure(s):"
  failures.each { |f| puts "  #{f}" }
  exit 1
end
